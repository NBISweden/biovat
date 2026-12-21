nextflow.enable.types = true

//
// Variant calling pipeline: splits the genome into chunks, calls variants per chunk with bcftools or GATK,
// and concatenates the chunks into one joint callset
//

include { SPLITGENOME                  } from '../../modules/local/splitgenome/main'
include { BCFTOOLS_MPILEUP_MULTISAMPLE } from '../../modules/local/bcftools/mpileup_multisample/main'
include { BCFTOOLS_MPILEUP             } from '../../modules/nf-core/bcftools/mpileup/main'
include { BCFTOOLS_MERGE               } from '../../modules/nf-core/bcftools/merge/main'
include { BCFTOOLS_VIEW                } from '../../modules/nf-core/bcftools/view/main'
include { BCFTOOLS_CONCAT              } from '../../modules/nf-core/bcftools/concat/main'
include { GATK4_HAPLOTYPECALLER        } from '../../modules/nf-core/gatk4/haplotypecaller/main'
include { GATK4_GENOMICSDBIMPORT       } from '../../modules/nf-core/gatk4/genomicsdbimport/main'
include { GATK4_GENOTYPEGVCFS          } from '../../modules/nf-core/gatk4/genotypegvcfs/main'
include { workflow as VARIANT_QC       } from '../variant_qc'
include { REFERENCE_VALUE              } from '../../subworkflows/local/utils_reference/main'
include { checkGatkContigLengths       } from '../../subworkflows/local/utils_reference/main'
include { checkGatkReferenceNames      } from '../../subworkflows/local/utils_reference/main'
include { STAGE_HELP                   } from '../../subworkflows/local/utils_stage_help/main'
include { checkStageInput              } from '../../subworkflows/local/utils_stage_help/main'
include { checkSampleFields            } from '../../subworkflows/local/utils_stage_help/main'
include { alignmentRows                } from '../../subworkflows/local/utils_stage_help/main'
include { checkNoRepeats               } from '../../subworkflows/local/utils_stage_help/main'
include { stageError                   } from '../../subworkflows/local/utils_stage_help/main'
include { MULTIQC_REPORT        } from '../../subworkflows/local/multiqc_report/main'
include { paramsSummaryMap       } from 'plugin/nf-schema'
include { paramsSummaryMultiqc   } from '../../subworkflows/nf-core/utils_nfcore_pipeline'
include { AlignmentSample               } from '../../types/samplesheet'

record Alignment {
    id       : String // sample name
    meta     : Record // read group information, requires pl
    alignment: Path   // BAM or CRAM file
    index    : Path   // index of the BAM or CRAM file
}

record SampleMetadata {
    sample    : String  // sample name
    population: String? // population of the sample, needed for every sample when grouping samples
}

params {
    samplesheet               : Channel<AlignmentSample>? // alignments to call, as a CSV with the columns sample, library_id, platform, single_end, alignment and index
    alignments                : Channel<Alignment>?     // alternative to the samplesheet: alignments with their meta record, from a YAML or JSON file or a calling pipeline
    sample_metadata           : Channel<SampleMetadata>? // sample metadata (CSV with the columns sample and population), only used with group_samples
    variant_caller            : String = 'bcftools_multisample' // variant caller: 'bcftools_multisample', 'bcftools_single' or 'gatk'
    chunk_size                : Integer?                // chunk size (bp) for splitting the genome, default is dynamic
    min_length                : Integer = 1000          // minimum contig length (bp) to be called
    callset_prefix            : String = 'all_samples'  // file name prefix of the VCF with all samples
    enable_group_samples      : Boolean = false         // group samples into populations (bcftools_multisample only), needs sample_metadata
    enable_save_mpileup       : Boolean = false         // keep the bcftools mpileup output (bcftools_multisample and bcftools_single)
    enable_baq                : Boolean = false         // compute base alignment quality in bcftools mpileup (bcftools_multisample and bcftools_single)
    enable_multiallelic_caller: Boolean = true          // bcftools call --multiallelic-caller, else --consensus-caller (bcftools_multisample only, bcftools_single always uses the multiallelic caller)
    enable_variants_only      : Boolean = true          // bcftools call --variants-only (false: write every site). bcftools_single, gVCF covers every site. When true, REF blocks of merged gVCFs are subsequently dropped
    bcftools_mpileup_extra    : String = ''             // additional arguments for bcftools mpileup
    bcftools_call_extra       : String = ''             // additional arguments for bcftools call
    fasta                     : Value<Path>?            // reference fasta, required
    fai                       : Value<Path>?            // fai index of the reference fasta, required
    dict                      : Value<Path>?            // sequence dictionary of the reference fasta, required for gatk
    enable_variant_qc         : Boolean = true          // run quality checks on the joint callset
    enable_stage_multiqc       : Boolean = true // run MultiQC on the files of this stage. A calling pipeline that runs MultiQC on the files of all its stages sets it to false. multiqc_files is emitted either way
    multiqc_config             : Path?
    multiqc_title              : String?
    multiqc_logo               : Path?
    multiqc_methods_description: Path?
    help                      : String? = null
    help_full                 : Boolean = false
}

workflow {

    main:
    STAGE_HELP(params.help, params.help_full, "${moduleDir}/nextflow_schema.json", 'nextflow run pipelines/call_variants --samplesheet alignments.csv --fasta reference.fasta --fai reference.fasta.fai')
    checkStageInput(params.samplesheet, params.alignments, 'alignments')
    if ( !params.fasta || !params.fai ) {
        error "Variant calling requires --fasta and --fai"
    }
    if ( !(params.variant_caller in [ 'bcftools_multisample', 'bcftools_single', 'gatk' ]) ) {
        error "Unknown variant_caller '${params.variant_caller}', expected bcftools_multisample, bcftools_single or gatk"
    }
    if ( params.variant_caller == 'gatk' && !params.dict ) {
        error "--variant_caller gatk requires --dict"
    }
    if ( params.sample_metadata && !params.enable_group_samples ) {
        log.warn "--sample_metadata is ignored without --enable_group_samples"
    }
    if ( params.enable_group_samples && !params.sample_metadata ) {
        error "--enable_group_samples requires --sample_metadata"
    }
    if ( params.enable_group_samples && params.variant_caller != 'bcftools_multisample' ) {
        error "--enable_group_samples is only used by --variant_caller bcftools_multisample"
    }
    if ( params.enable_group_samples && !params.enable_multiallelic_caller ) {
        error "Population grouping with --enable_group_samples requires the multiallelic caller. Set --enable_multiallelic_caller true or remove --enable_group_samples"
    }
    if ( params.variant_caller == 'bcftools_single' && !params.enable_multiallelic_caller ) {
        error "--variant_caller bcftools_single writes gVCFs, which bcftools call only does with the multiallelic caller. Set --enable_multiallelic_caller true or use --variant_caller bcftools_multisample"
    }
    reference = REFERENCE_VALUE(params.fasta, params.fai, true)
    if ( params.variant_caller == 'gatk' ) {
        // Checked in the channel itself, so that nothing using the fai starts before the check passes
        reference = reference.combine(params.dict).map { ref_files, dict ->
            checkGatkContigLengths(ref_files.fai)
            checkGatkReferenceNames(ref_files.fasta, ref_files.fai, dict)
            ref_files
        }
    }

    // Alignments: from the samplesheet, or given with their meta record
    samplesheet_alignments = channel.empty()
    if ( params.samplesheet ) {
        samplesheet_alignments = params.samplesheet.toList().flatMap { rows -> alignmentRows(rows, false) }.map { row ->
            checkSampleFields(row.sample, row.library_id, null, row.platform)
            record(
                id       : row.sample,
                meta     : record(pl: row.platform),
                alignment: row.alignment,
                index    : row.index
            )
        }
    }
    given_alignments = channel.empty()
    if ( params.alignments ) {
        given_alignments = params.alignments.map { aln -> record(id: aln.id, meta: record(pl: aln.meta.pl), alignment: aln.alignment, index: aln.index) }
    }
    // A sample is one alignment per platform. Several alignments of a sample have the same name and read group,
    // which GATK rejects and bcftools reads as one file
    alignments = samplesheet_alignments.mix(given_alignments).toList().flatMap { rows ->
        checkNoRepeats(rows, { row -> [ row.id, row.meta.pl ] }, "Variant calling needs one alignment per sample and platform. Merge the alignments of a sample first (the merge stage).")
    }

    // Split the reference genome into chunks (BED intervals) for parallelization
    splitgenome = SPLITGENOME(
        reference.map { ref -> record(id: ref.id, meta: null, fai: ref.fai, chunk_size: params.chunk_size, min_length: params.min_length, splitgenome_args: null) }
    )
    // Carry the chunk count so that concatenation knows when all chunks are there
    bed_intervals = splitgenome.flatMap { out ->
        def beds = out.chunks
        beds.collect { bed -> record(chunk: bed.baseName, chunk_bed: bed, n_chunks: beds.size()) }
    }

    // Make contig exclusions visible on the console when they cover more than 5% of the reference
    splitgenome.subscribe { out -> warnExcludedRegions(out.summary, params.min_length) }

    // Population file for bcftools call --group-samples, listing every sample in the sample metadata.
    // Names in the population file but not in the VCF are ignored
    population = channel.value(record(file: null))
    if ( params.enable_group_samples ) {
        population = params.sample_metadata
            .toList()
            .flatMap { samples ->
                if ( samples.isEmpty() ) {
                    stageError "--enable_group_samples requires --sample_metadata to list the samples. It has no rows"
                }
                return samples
            }
            .map { sample ->
                if ( !sample.population ) {
                    stageError "--enable_group_samples requires a population for every sample in --sample_metadata. Missing for: ${sample.sample}"
                }
                "${sample.sample}\t${sample.population}"
            }
            .collectFile(name: 'sample_population.tsv', newLine: true, sort: true)
            .collect()
            .map { files -> record(file: files.toList()[0]) }
    }

    // Every caller makes per-chunk calls as record(meta, chunk, vcf, index), concatenated below
    chunk_calls = channel.empty()
    mpileup     = channel.empty()

    // bcftools: multi-sample joint calling
    if ( params.variant_caller == 'bcftools_multisample' ) {
        // Group all samples of a platform into one callset
        grouped = alignments
            .map { aln -> tuple(params.callset_prefix + '.' + aln.meta.pl, aln) }
            .groupBy()
            .map { group, alns ->
                // one alignment per sample and platform (checked above): sort by sample id so the VCF sample columns
                // don't depend on channel arrival order
                def sorted = alns.toSorted { a, b -> a.id <=> b.id }
                record(
                    id     : group,
                    samples: sorted.collect { aln -> aln.id },
                    bams   : sorted.collect { aln -> aln.alignment }.toList(),
                    indexes: sorted.collect { aln -> aln.index }.toList()
                )
            }
        // Combine each group with BED intervals for region-specific parallel calling
        mpileup_calls = BCFTOOLS_MPILEUP_MULTISAMPLE(
            grouped
                .combine(bed_intervals)
                .combine(reference)
                .combine(population)
                .map { group, bed, ref, pop ->
                    record(
                        id                   : "${group.id}.${bed.chunk}",
                        meta                 : record(group_id: group.id, samples: group.samples, chunk: bed.chunk, n_chunks: bed.n_chunks),
                        bams                 : group.bams,
                        indexes              : group.indexes,
                        intervals            : bed.chunk_bed,
                        fasta                : ref.fasta,
                        fai                  : ref.fai,
                        save_mpileup         : params.enable_save_mpileup,
                        group_samples        : params.enable_group_samples,
                        population_file      : pop.file,
                        bcftools_mpileup_args: [ params.enable_baq ? '' : '--no-BAQ', params.bcftools_mpileup_extra ].findAll { arg -> arg != '' }.join(' '),
                        bcftools_call_args   : [ params.enable_multiallelic_caller ? '--multiallelic-caller' : '--consensus-caller', params.enable_variants_only ? '--variants-only' : '', params.bcftools_call_extra ].findAll { arg -> arg != '' }.join(' '),
                        output_prefix        : null
                    )
                }
        )
        chunk_calls = mpileup_calls.map { out -> record(meta: out.meta, chunk: out.meta.chunk, vcf: out.vcf, index: out.index) }
        mpileup     = mpileup_calls
            .filter { out -> out.mpileup != null }
            .map { out -> record(meta: out.meta, mpileup: out.mpileup) }
    }

    // bcftools: per-sample calling to gVCFs, then merging the gVCFs of each chunk. Samples are called one by one, so a
    // site is not genotyped again across samples, unlike bcftools_multisample and gatk
    if ( params.variant_caller == 'bcftools_single' ) {
        // BCFTOOLS_MPILEUP (mpileup | call | reheader | view) in gVCF mode, for each sample and chunk
        single_calls = BCFTOOLS_MPILEUP(
            alignments
                .combine(bed_intervals)
                .combine(reference)
                .map { aln, bed, ref ->
                    record(
                        id                   : aln.id,
                        meta                 : record(pl: aln.meta.pl, chunk: bed.chunk),
                        bam                  : aln.alignment,
                        index                : aln.index,
                        intervals_mpileup    : bed.chunk_bed,
                        fasta                : ref.fasta,
                        fai                  : ref.fai,
                        save_mpileup         : params.enable_save_mpileup,
                        // --gvcf 0 puts every non-variant site in a block. FORMAT/DP is what the blocks are made from
                        bcftools_mpileup_args: [ params.enable_baq ? '' : '--no-BAQ', '--annotate FORMAT/DP,FORMAT/AD', params.bcftools_mpileup_extra ].findAll { arg -> arg != '' }.join(' '),
                        bcftools_call_args   : [ '--multiallelic-caller', '--gvcf 0', params.bcftools_call_extra ].findAll { arg -> arg != '' }.join(' '),
                        bcftools_view_args   : '--output-type z --write-index=csi',
                        // the chunk is part of the name, as the gVCFs of all chunks of a sample are different files
                        output_prefix        : "${aln.id}.${bed.chunk}"
                    )
                }
        )
        // Merge the gVCFs of a chunk and platform callset. The index files are only staged next to the gVCFs, so they are
        // grouped on their own to get a bag
        gvcfs_by_chunk = single_calls
            .map { out ->
                def callset = params.callset_prefix + '.' + out.meta.pl
                tuple(record(id: callset + '.' + out.meta.chunk, callset: callset, chunk: out.meta.chunk), record(sample: out.id, gvcf: out.vcf))
            }
            .groupBy()
            .map { group, gvcfs ->
                // sort by sample id so the VCF sample columns don't depend on channel arrival order
                def sorted = gvcfs.toSorted { left, right -> left.sample <=> right.sample }
                record(id: group.id, callset: group.callset, chunk: group.chunk, samples: sorted.collect { gvcf -> gvcf.sample }, gvcfs: sorted.collect { gvcf -> gvcf.gvcf }.toList())
            }
        gvcf_indexes_by_chunk = single_calls
            .map { out -> tuple(record(id: params.callset_prefix + '.' + out.meta.pl + '.' + out.meta.chunk), out.index) }
            .groupBy()
            .map { group, indexes -> record(id: group.id, tbis: indexes) }
        merged = BCFTOOLS_MERGE(
            gvcfs_by_chunk
                .join(gvcf_indexes_by_chunk, by: 'id')
                .join(bed_intervals, by: 'chunk')
                .combine(reference)
                .map { chunk, ref ->
                    record(
                        id                 : chunk.id,
                        meta               : record(group_id: chunk.callset, samples: chunk.samples, chunk: chunk.chunk, n_chunks: chunk.n_chunks),
                        // the sorted file names would give the order of the samples, and the ids sort like the names
                        vcfs               : chunk.gvcfs,
                        tbis               : chunk.tbis,
                        bed                : null,
                        fasta              : ref.fasta,
                        fai                : ref.fai,
                        // --gvcf takes the reference, by its file name in the task. --force-single allows a callset of one sample
                        bcftools_merge_args: "--gvcf ${ref.fasta.name} --force-single --output-type z --write-index=csi",
                        output_prefix      : params.enable_variants_only ? "${chunk.id}.merged" : null
                    )
                }
        )
        chunk_calls = merged.map { out -> record(meta: out.meta, chunk: out.meta.chunk, vcf: out.vcf, index: out.index) }
        // The merged gVCFs have a block for every stretch of reference sites. Drop the records without an alternate allele,
        // as the other callers do, unless --enable_variants_only is off
        if ( params.enable_variants_only ) {
            variants = BCFTOOLS_VIEW(
                merged.map { out ->
                    record(
                        id                : out.id,
                        meta              : out.meta,
                        vcf               : out.vcf,
                        index             : out.index,
                        regions           : null,
                        targets           : null,
                        samples           : null,
                        bcftools_view_args: '--min-alleles 2 --output-type z --write-index=csi',
                        output_prefix     : null
                    )
                }
            )
            chunk_calls = variants.map { out -> record(meta: out.meta, chunk: out.meta.chunk, vcf: out.vcf, index: out.index) }
        }
        mpileup = single_calls
            .filter { out -> out.mpileup != null }
            .map { out -> record(meta: out.meta, mpileup: out.mpileup) }
    }

    // GATK4: per-sample calling and joint genotyping
    if ( params.variant_caller == 'gatk' ) {
        // GATK4_HAPLOTYPECALLER in gvcf mode, for each sample and chunk
        haplotypecaller = GATK4_HAPLOTYPECALLER(
            alignments
                .combine(bed_intervals)
                .combine(reference)
                .combine(params.dict)
                .map { aln, bed, ref, dict ->
                    record(
                        id                        : aln.id,
                        meta                      : record(pl: aln.meta.pl, chunk: bed.chunk),
                        input                     : aln.alignment,
                        input_index               : aln.index,
                        intervals                 : bed.chunk_bed,
                        dragstr_model             : null,
                        fasta                     : ref.fasta,
                        fai                       : ref.fai,
                        dict                      : dict,
                        dbsnp                     : null,
                        dbsnp_tbi                 : null,
                        // Per-sample GVCFs for joint genotyping. The .g suffix gives *.g.vcf.gz, which GATK expects for GVCFs
                        gatk4_haplotypecaller_args: '--emit-ref-confidence GVCF',
                        output_prefix             : "${aln.id}.${bed.chunk}.g"
                    )
                }
        )
        // Consolidate the GVCFs of a chunk into one GenomicsDB workspace per chunk and platform callset. The index files
        // are only staged next to the GVCFs, so they are grouped on their own to get a bag
        gvcfs_by_workspace = haplotypecaller
            .map { out ->
                def callset = params.callset_prefix + '.' + out.meta.pl
                tuple(record(id: callset + '.' + out.meta.chunk, callset: callset, chunk: out.meta.chunk), record(sample: out.id, gvcf: out.vcf))
            }
            .groupBy()
            .map { workspace, gvcfs ->
                // sort by sample id so the workspace sample order doesn't depend on channel arrival order
                def sorted = gvcfs.toSorted { a, b -> a.sample <=> b.sample }
                record(id: workspace.id, callset: workspace.callset, chunk: workspace.chunk, samples: sorted.collect { gvcf_row -> gvcf_row.sample }, gvcfs: sorted.collect { gvcf_row -> gvcf_row.gvcf }.toList())
            }
        tbis_by_workspace = haplotypecaller
            .map { out -> tuple(record(id: params.callset_prefix + '.' + out.meta.pl + '.' + out.meta.chunk), out.tbi) }
            .groupBy()
            .map { workspace, tbis -> record(id: workspace.id, tbis: tbis) }
        genomicsdbimport = GATK4_GENOMICSDBIMPORT(
            gvcfs_by_workspace
                .join(tbis_by_workspace, by: 'id')
                .join(bed_intervals, by: 'chunk')
                .map { chunk ->
                    record(
                        id                         : chunk.id,
                        meta                       : record(group_id: chunk.callset, samples: chunk.samples, chunk: chunk.chunk, n_chunks: chunk.n_chunks),
                        vcf                        : chunk.gvcfs,
                        tbi                        : chunk.tbis,
                        interval_file              : chunk.chunk_bed,
                        interval_value             : null,
                        wspace                     : null,
                        run_intlist                : false, // create a new workspace rather than list an existing one's intervals
                        run_updatewspace           : false, // create a new workspace rather than add samples to an existing one
                        input_map                  : false, // pass GVCFs as --variant rather than a sample name map
                        // Import samples in batches of 50, per "broadinstitute/warp" repo code & GATK recommendation
                        // https://gatk.broadinstitute.org/hc/en-us/articles/360035889971--How-to-Consolidate-GVCFs-for-joint-calling-with-GenotypeGVCFs
                        // Store all contigs of a chunk in one GenomicsDB partition instead of one per contig (better performance for fragmented regions/genomes)
                        // https://github.com/broadinstitute/gatk/pull/6681
                        gatk4_genomicsdbimport_args: '--batch-size 50 --merge-contigs-into-num-partitions 1',
                        output_prefix              : null
                    )
                }
        )
        // Joint genotyping per chunk, from the GenomicsDB workspace
        // Note: chunks are whole contigs, so no call can span a chunk boundary and no boundary filtering is needed.
        // However, if we eventually support splitting contigs (e.g. contigs too long for a .tbi index), add
        // gatk4_genotypegvcfs_args '--variant-output-filtering STARTS_IN' here to avoid duplicate calls at chunk boundaries,
        // and drop --merge-contigs-into-num-partitions from GATK4_GENOMICSDBIMPORT, which needs whole contigs
        genotypegvcfs = GATK4_GENOTYPEGVCFS(
            genomicsdbimport
                .map { out -> record(id: out.id, meta: out.meta, chunk: out.meta.chunk, genomicsdb: out.genomicsdb) }
                .join(bed_intervals, by: 'chunk')
                .combine(reference)
                .combine(params.dict)
                .map { chunk, ref, dict ->
                    record(
                        id                      : chunk.id,
                        meta                    : chunk.meta,
                        input                   : chunk.genomicsdb,
                        gvcf_index              : null,
                        intervals               : chunk.chunk_bed,
                        intervals_index         : null,
                        fasta                   : ref.fasta,
                        fai                     : ref.fai,
                        dict                    : dict,
                        dbsnp                   : null,
                        dbsnp_tbi               : null,
                        gatk4_genotypegvcfs_args: null,
                        output_prefix           : null
                    )
                }
        )
        chunk_calls = genotypegvcfs.map { out -> record(meta: out.meta, chunk: out.meta.chunk, vcf: out.vcf, index: out.tbi) }
    }

    // TODO: add parabricks haplotype caller and genotype gvcfs

    // Concatenate the genome chunks of each group using BCFTOOLS_CONCAT.
    // groupKey with the chunk count releases a callset as soon as its last chunk arrives
    vcf_groups = chunk_calls
        .map { call ->
            // tag the joint VCF (and the variant QC named after it) with the caller, e.g. <callset_prefix>.<platform>.gatk
            tuple(groupKey("${call.meta.group_id}.${params.variant_caller}", call.meta.n_chunks), call)
        }
        .groupBy()
        .map { _group, calls ->
            // sort files by chunk id (e.g. "chunk_00002") to preserve genomic order
            def sorted = calls.toSorted { a, b -> a.chunk <=> b.chunk }
            def id = "${sorted[0].meta.group_id}.${params.variant_caller}"
            record(id: id, meta: record(samples: sorted[0].meta.samples), vcfs: sorted.collect { call -> call.vcf }.toList())
        }
    // The index files are only staged next to the VCFs, so they are grouped on their own to get a bag
    chunk_indexes = chunk_calls
        .map { call -> tuple(groupKey("${call.meta.group_id}.${params.variant_caller}", call.meta.n_chunks), call.index) }
        .groupBy()
        .map { group, indexes -> record(id: "${group}", tbi: indexes) }
    chunk_groups = vcf_groups.join(chunk_indexes, by: 'id')
    // A single chunk skips concatenation. It is renamed to the group meta id when published
    to_concat = chunk_groups.filter { group -> group.vcfs.size() > 1 }
    skipped   = chunk_groups
        .filter { group -> group.vcfs.size() == 1 }
        .map { group -> record(id: group.id, meta: group.meta, vcf: group.vcfs[0], index: group.tbi.toList()[0]) }
    concat = BCFTOOLS_CONCAT(
        to_concat.map { group ->
            record(
                id                  : group.id,
                meta                : group.meta,
                vcfs                : group.vcfs,
                tbi                 : group.tbi,
                bcftools_concat_args: '--write-index=csi --output-type z',
                output_prefix       : null
            )
        }
    )
    // The concatenated VCFs with their indexes, for variant QC and publishing
    variant_calls = concat
        .map { out -> record(id: out.id, meta: out.meta, vcf: out.vcf, index: out.index) }
        .mix(skipped)

    // CALL_VARIANTS:VARIANT_QC
    bcftools_stats          = channel.empty()
    vcftools_tstv_counts    = channel.empty()
    vcftools_tstv_qual      = channel.empty()
    vcftools_filter_summary = channel.empty()
    vcftools_relatedness2   = channel.empty()
    qc_multiqc_files        = channel.empty()
    if ( params.enable_variant_qc ) {
        variant_qc = VARIANT_QC(
            record(
                enable_stage_multiqc: false,
                variant_calls: variant_calls,
                fasta        : params.fasta
            )
        )
        bcftools_stats          = variant_qc.bcftools_stats
        vcftools_tstv_counts    = variant_qc.vcftools_tstv_counts
        vcftools_tstv_qual      = variant_qc.vcftools_tstv_qual
        vcftools_filter_summary = variant_qc.vcftools_filter_summary
        vcftools_relatedness2   = variant_qc.vcftools_relatedness2
        qc_multiqc_files        = variant_qc.multiqc_files
    }

    multiqc_files = splitgenome.map { out -> out.summary }.mix(qc_multiqc_files)

    // MultiQC and software versions of this stage
    multiqc  = channel.empty()
    versions = channel.empty()
    if ( params.enable_stage_multiqc ) {
        report   = MULTIQC_REPORT(
            multiqc_files,
            params.multiqc_config,
            params.multiqc_logo,
            params.multiqc_title,
            params.multiqc_methods_description,
            paramsSummaryMultiqc(paramsSummaryMap(parameters_schema: "${moduleDir}/nextflow_schema.json"))
        )
        multiqc  = channel.empty().mix(report.multiqc)
        versions = report.versions
    }

    publish:
    genome_chunks           = splitgenome.map { out -> record(meta: out.meta, chunks: out.chunks, excluded: out.excluded) } // record(meta, chunks, excluded)
    variant_calls           = variant_calls                                                                                  // record(id, meta, vcf, index)
    mpileup                 = mpileup                                                                                        // record(id, meta, vcf, index, mpileup)
    bcftools_stats          = bcftools_stats
    vcftools_tstv_counts    = vcftools_tstv_counts
    vcftools_tstv_qual      = vcftools_tstv_qual
    vcftools_filter_summary = vcftools_filter_summary
    vcftools_relatedness2   = vcftools_relatedness2
    multiqc_files           = multiqc_files
    multiqc               = multiqc
    versions               = versions

}

output {
    genome_chunks          : Value<Record> { path 'genome_chunk_bed_files' }
    variant_calls          : Channel<Record> {
        path { call ->
            // Named from the group meta, as a single-chunk call skips BCFTOOLS_CONCAT and keeps its chunk file name
            call.vcf   >> "variant_calls/${call.id}.vcf.gz"
            call.index >> "variant_calls/${call.id}.vcf.gz.${call.index.extension}"
        }
    }
    mpileup                : Channel<Record> { path 'mpileup' }
    bcftools_stats         : Channel<Record> { path 'bcftools_stats' }
    vcftools_tstv_counts   : Channel<Record> { path 'vcftools' }
    vcftools_tstv_qual     : Channel<Record> { path 'vcftools' }
    vcftools_filter_summary: Channel<Record> { path 'vcftools' }
    vcftools_relatedness2  : Channel<Record> { path 'vcftools' }
    multiqc_files          : Channel<Path> {
        path 'multiqc_files'
        enabled !params.enable_stage_multiqc // published only when the stage report is off, for a MultiQC run of your own
    }
    multiqc                : Channel<Record> { path 'multiqc' }
    versions               : Channel<Path> { path 'pipeline_info' }
}

// Warn when the contigs left out by min_length cover more than 5% of the reference
def warnExcludedRegions(summary: Path, min_length: Integer) {
    def rows = summary.readLines().findAll { line -> line && !line.startsWith('#') }.collect { line -> line.tokenize('\t') }.toList()
    if ( rows.size() == 2 ) {
        def headers = rows[0]
        def values  = rows[1]
        def excluded_percent = values[headers.indexOf('Excluded %')]
        if ( excluded_percent.toDouble() > 5 ) {
            log.warn(
                "--min_length (${min_length} bp) excluded ${values[headers.indexOf('Regions excluded')]} reference regions " +
                "(${values[headers.indexOf('Bp excluded')]} bp, ${excluded_percent}% of the reference) from variant calling. " +
                "They are listed in genome_chunk_bed_files/excluded_regions.tsv."
            )
        }
    }
}
