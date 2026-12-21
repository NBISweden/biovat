#!/usr/bin/env nextflow
/*
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    BioVAT
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    Github : https://github.com/NBISweden/biovat

    BioVAT composes the stage pipelines in pipelines/, each of which can also be run on its own.
    This pipeline can be run directly or included by another pipeline:
        include { workflow as BIOVAT } from './biovat/main.nf'
----------------------------------------------------------------------------------------
*/

nextflow.enable.types = true

include { PIPELINE_INITIALISATION } from './subworkflows/local/utils_nfcore_biovat_pipeline'
include { PIPELINE_COMPLETION     } from './subworkflows/local/utils_nfcore_biovat_pipeline'
include { readSamplesheet         } from './subworkflows/local/utils_nfcore_biovat_pipeline'
include { readSampleMetadata      } from './subworkflows/local/utils_nfcore_biovat_pipeline'
include { readGroupMeta           } from './subworkflows/local/utils_nfcore_biovat_pipeline'
include { sampleToRow             } from './subworkflows/local/utils_nfcore_biovat_pipeline'
include { validateSamplesheetRows } from './subworkflows/local/utils_nfcore_biovat_pipeline'
include { validateReferenceGates  } from './subworkflows/local/utils_nfcore_biovat_pipeline'
include { rikerActive             } from './subworkflows/local/utils_nfcore_biovat_pipeline'
include { isLongReadPlatform      } from './subworkflows/local/utils_nfcore_biovat_pipeline'
include { logRootCause            } from './subworkflows/local/utils_stage_help/main'
include { checkParabricksMarkdup  } from './subworkflows/local/utils_stage_help/main'
include { REFERENCE_UTILS         } from './subworkflows/local/utils_reference/main'
include { paramsSummaryMap        } from 'plugin/nf-schema'
include { paramsSummaryMultiqc    } from './subworkflows/nf-core/utils_nfcore_pipeline'

// Each analysis stage is a pipeline, composed here with regular dataflow logic
include { workflow as READ_QC            } from './pipelines/read_qc'
include { workflow as TRIM_READS         } from './pipelines/trim_reads'
include { workflow as ALIGN_READS        } from './pipelines/align_reads'
include { workflow as INGEST_BAM_OR_CRAM } from './pipelines/ingest_bam_or_cram'
include { workflow as MERGE_TO_LIBRARY   } from './pipelines/merge'
include { workflow as MARK_DUPLICATES    } from './pipelines/mark_duplicates'
include { workflow as MERGE_TO_SAMPLE    } from './pipelines/merge'
include { workflow as CALL_VARIANTS      } from './pipelines/call_variants'
include { MULTIQC_REPORT                 } from './subworkflows/local/multiqc_report/main'
include { Sample                          } from './types/samplesheet'

// Pipeline parameters and their defaults. Parameters that only the config reads are defined in nextflow.config
params {

    // Input options
    input                      : String?              // path to the samplesheet, validated against assets/schema_input.json
    samplesheet                : Channel<Sample>?     // alternative to input for pipelines that include BioVAT
    sample_metadata            : String?              // path to the sample metadata sheet, validated against assets/schema_sample_metadata.json
    fasta                      : Path?

    // Workflow stage gating options
    enable_raw_read_qc         : Boolean = true
    enable_trim                : Boolean = true
    enable_align               : Boolean = true
    enable_align_qc            : Boolean = true
    enable_mark_duplicates     : Boolean = true
    enable_variant_calling     : Boolean = true
    enable_variant_qc          : Boolean = true

    // Read trimming options
    adapter_fasta              : Path?
    enable_save_trimmed_fail   : Boolean = false
    enable_save_merged         : Boolean = false

    // Alignment options
    aligner                    : String = 'bwa-mem3'
    enable_cram_format         : Boolean = false

    // Alignment QC options
    enable_riker               : Boolean = true
    enable_qualimap            : Boolean = false

    // Duplicate marking options
    duplicate_marker           : String = 'samtools'
    enable_remove_duplicates   : Boolean = false
    optical_distance           : Integer = 100

    // Variant calling options
    callset_prefix             : String = 'all_samples'
    variant_caller             : String = 'bcftools_multisample'
    chunk_size                 : Integer?
    min_length                 : Integer = 1000

    // BCFtools multi-sample variant calling options
    enable_save_mpileup        : Boolean = false
    enable_baq                 : Boolean = false
    enable_multiallelic_caller : Boolean = true
    enable_variants_only       : Boolean = true
    bcftools_mpileup_extra     : String = ''
    bcftools_call_extra        : String = ''

    // MultiQC options
    multiqc_config             : Path?
    multiqc_title              : String?
    multiqc_logo               : Path?
    multiqc_methods_description: Path?

    // Boilerplate options
    outdir                     : String?
    monochrome_logs            : Boolean = false
    help                       : String? = null
    help_full                  : Boolean = false
    show_hidden                : Boolean = false
    version                    : Boolean = false

    // Schema validation. Set to false when including BioVAT in another pipeline
    validate_params            : Boolean = true

}

// Entry workflow
// The outputs of a stage are Channel<Record>. Pick the fields of Alignment, which the next stage takes
def toAlignments(alignments) {
    return alignments.map { aln -> record(id: aln.id, meta: aln.meta, alignment: aln.alignment, index: aln.index, single_end: aln.single_end) }
}

workflow {

    main:
    // Gating parameters, passed as a single record
    enable = record(
        raw_read_qc      : params.enable_raw_read_qc,
        trim             : params.enable_trim,
        align            : params.enable_align,
        align_qc         : params.enable_align_qc,
        mark_duplicates  : params.enable_mark_duplicates,
        variant_calling  : params.enable_variant_calling,
        variant_qc       : params.enable_variant_qc,
        cram_format      : params.enable_cram_format,
        riker            : params.enable_riker,
        qualimap         : params.enable_qualimap
    )

    // nf-schema cannot validate a channel param (it never finishes), so validation is skipped when a calling
    // pipeline passes a samplesheet channel. The command line route (--input) is validated
    if ( params.samplesheet && params.validate_params ) {
        log.warn "Parameter validation is skipped when a samplesheet channel is given. Set validate_params to false to silence this warning"
    }

    PIPELINE_INITIALISATION(
        params.version,
        params.validate_params && !params.samplesheet,
        params.monochrome_logs,
        args,
        params.outdir,
        params.help == 'false' ? null : params.help,
        params.help_full,
        params.show_hidden,
        enable
    )
    if ( enable.mark_duplicates ) {
        checkParabricksMarkdup(params.duplicate_marker, params.enable_remove_duplicates)
    }

    // 'requires' is a record of internal dependency relationships
    // MERGE_TO_LIBRARY (readgroup -> library) and MERGE_TO_SAMPLE (library -> sample, post-deduplication)
    // are triggered when a downstream consumer needs alignments merged to respective levels
    requires = record(
        merge_to_library: enable.mark_duplicates,
        merge_to_sample : enable.variant_calling,
        // Providing --sample_metadata groups samples into populations during bcftools_multisample variant calling
        group_samples   : enable.variant_calling && params.variant_caller == 'bcftools_multisample' && params.sample_metadata != null,
        // GATK tools need a sequence dictionary alongside the reference fasta
        dict            : enable.variant_calling && params.variant_caller == 'gatk',
        // .fai is used for certain CRAM processes, and unconditionally by riker and variant calling. The samplesheet rows aren't
        // visible here, so assume BAM/CRAM input rows may exist (ALIGNMENT_QC runs on them during ingestion)
        fai             : enable.cram_format || rikerActive(enable, true) || enable.variant_calling
    )

    // Sample population metadata, from --sample_metadata (validated by nf-schema)
    sample_metadata_rows = readSampleMetadata(params.sample_metadata)

    // The parameters that the samplesheet checks depend on, passed as the 'options' input of validateSamplesheetRows
    options = record(
        has_reference      : params.fasta != null,
        variant_caller     : params.variant_caller,
        multiallelic_caller: params.enable_multiallelic_caller,
        sample_metadata    : params.sample_metadata != null
    )
    // Samplesheet rows as records: record(meta, files). They come from the --input file (validated by nf-schema)
    // or from a samplesheet channel given by a calling pipeline
    if ( params.input && params.samplesheet ) {
        error "Provide either --input or a samplesheet channel, not both"
    }
    if ( params.input ) {
        // The rows are known here, so they are checked before any stage is called. A stage that finds the same problem
        // (a missing reference, for example) reports it with the name of its own parameter, and would do so first
        input_rows = readSamplesheet(params.input)
        validateSamplesheetRows(input_rows, sample_metadata_rows, enable, options)
        samplesheet = channel.fromList(input_rows)
    } else if ( params.samplesheet ) {
        // The rows of a channel are checked late, after the stages are set up, and a stage would report the missing
        // reference first with the name of its own parameter. Whatever the rows are, these stages need it
        validateReferenceGates(enable, params.fasta != null)
        // The rows of a channel are not known yet. Check them together, and release them only when the checks have passed
        samplesheet = params.samplesheet
            .map { sample -> sampleToRow(sample) }
            .toList()
            .flatMap { list ->
                // An error raised in a closure is reported without its message, so the message is logged first
                try {
                    return validateSamplesheetRows(list, sample_metadata_rows, enable, options)
                }
                catch ( e: Exception ) {
                    logRootCause(e)
                    throw e
                }
            }
    } else {
        error "Missing required parameter --input"
    }

    // Long-read rows (ONT, PACBIO) need their own preprocessing and variant callers. Until that path exists they are
    // branched off ahead of any preprocessing and excluded with a warning
    long_read_rows  = samplesheet.filter { row -> isLongReadPlatform(row.meta.pl) }
    short_read_rows = samplesheet.filter { row -> !isLongReadPlatform(row.meta.pl) }
    long_read_rows
        .map { row -> "${row.meta.read_group} (${row.meta.pl})" }
        .collect()
        .subscribe { skipped ->
            if ( skipped.size() > 0 ) {
                log.warn(
                    "Long-read platforms are not yet supported. " +
                    "These samplesheet read groups are excluded from the pipeline: ${skipped.toSorted().join(', ')}"
                )
            }
        }

    // Short read path: branch on whether preprocessing or BAM/CRAM ingestion is needed
    fastq_rows    = short_read_rows.filter { row -> row.meta.input_type == 'fastq' }
    bam_cram_rows = short_read_rows.filter { row -> row.meta.input_type == 'bam_cram' }
    reads         = fastq_rows.map { row -> record(id: row.meta.sample, meta: readGroupMeta(row.meta), reads: row.files, single_end: row.meta.single_end) }

    // The populations of the samples in the run. --sample_metadata can list samples that are not in --input, and those
    // are left out. The rows of a samplesheet channel are only known once they have all arrived
    run_sample_metadata = short_read_rows
        .map { row -> row.meta.sample }
        .collect()
        .flatMap { ids ->
            sample_metadata_rows
                .findAll { meta -> meta.sample in ids.toSet() }
                .collect { meta -> record(sample: meta.sample, population: meta.population) }
        }

    // Reference: the fasta and, if needed, its fai index. Stages take them as separate Value params
    fasta = null
    fai   = null
    dict  = null
    if ( params.fasta ) {
        reference = REFERENCE_UTILS(params.fasta, requires)
        fasta     = reference.map { ref -> ref.fasta }
        if ( requires.fai ) {
            fai = reference.map { ref -> ref.fai }
        }
        if ( requires.dict ) {
            dict = reference.map { ref -> ref.dict }
        }
    }

    multiqc_files = channel.empty()

    // Raw read quality checks
    raw_read_qc = channel.empty()
    if ( enable.raw_read_qc ) {
        read_qc       = READ_QC(record(reads: reads, enable_stage_multiqc: false)) // MultiQC runs once below, on the multiqc_files of all stages
        raw_read_qc   = read_qc.fastqc
        multiqc_files = multiqc_files.mix(read_qc.multiqc_files)
    }

    // Trim reads
    trim_reads = channel.empty()
    if ( enable.trim ) {
        trim = TRIM_READS(
            record(
                enable_stage_multiqc: false, // MultiQC runs once below, on the multiqc_files of all stages
                reads                   : reads,
                adapter_fasta           : params.adapter_fasta,
                enable_save_trimmed_fail: params.enable_save_trimmed_fail,
                enable_save_merged      : params.enable_save_merged
            )
        )
        trim_reads    = trim.fastp
        reads         = trim.trimmed_reads.map { fastq -> record(id: fastq.id, meta: fastq.meta, reads: fastq.reads, single_end: fastq.single_end) }
        multiqc_files = multiqc_files.mix(trim.multiqc_files)
    }

    // Align reads
    read_group_alignments = channel.empty()
    read_group_flagstat   = channel.empty()
    read_group_riker      = channel.empty()
    read_group_qualimap   = channel.empty()
    if ( enable.align ) {
        align = ALIGN_READS(
            record(
                enable_stage_multiqc: false, // MultiQC runs once below, on the multiqc_files of all stages
                reads             : reads,
                aligner           : params.aligner,
                fasta             : fasta,
                fai               : fai,
                enable_cram_format: enable.cram_format,
                enable_align_qc   : enable.align_qc,
                enable_riker      : enable.riker,
                enable_qualimap   : enable.qualimap
            )
        )
        read_group_alignments = align.alignments
        read_group_flagstat   = align.flagstat
        read_group_riker      = align.riker
        read_group_qualimap   = align.qualimap
        multiqc_files         = multiqc_files.mix(align.multiqc_files)
    }

    // User input BAM/CRAMs enter here
    // We assume they are aligned, but enforce sorting/indexing to ensure compatibility
    ingest = INGEST_BAM_OR_CRAM(
        record(
            enable_stage_multiqc: false, // MultiQC runs once below, on the multiqc_files of all stages
            bam_cram   : bam_cram_rows.map { row -> record(id: row.meta.sample, meta: readGroupMeta(row.meta), bam_cram: row.files[0], single_end: row.meta.single_end) },
            fasta      : fasta,
            fai        : fai,
            // validateReferenceRequirements has already required --fasta for the rows that need it, so without
            // one no BAM/CRAM row needs Riker or CRAM decoding (a run without BAM/CRAM rows must work without a reference)
            enable_cram_format: enable.cram_format && params.fasta != null,
            enable_align_qc   : enable.align_qc,
            enable_riker      : enable.riker && params.fasta != null,
            enable_qualimap   : enable.qualimap
        )
    )
    multiqc_files         = multiqc_files.mix(ingest.multiqc_files)
    alignments_to_process = toAlignments(read_group_alignments.mix(ingest.alignments))

    // Merge lane alignments to library level
    library_alignments = channel.empty()
    library_flagstat   = channel.empty()
    library_riker      = channel.empty()
    library_qualimap   = channel.empty()
    if ( requires.merge_to_library ) {
        merge_library = MERGE_TO_LIBRARY(
            record(
                enable_stage_multiqc: false, // MultiQC runs once below, on the multiqc_files of all stages
                alignments        : alignments_to_process,
                level             : 'library',
                fasta             : fasta,
                fai               : fai,
                enable_cram_format: enable.cram_format,
                enable_align_qc   : enable.align_qc,
                enable_riker      : enable.riker,
                enable_qualimap   : enable.qualimap
            )
        )
        alignments_to_process = toAlignments(merge_library.alignments)
        library_alignments    = merge_library.merged
        library_flagstat      = merge_library.flagstat
        library_riker         = merge_library.riker
        library_qualimap      = merge_library.qualimap
        multiqc_files         = multiqc_files.mix(merge_library.multiqc_files)
    }

    // Deduplicate library alignments
    mark_duplicates_alignments = channel.empty()
    mark_duplicates_metrics    = channel.empty()
    mark_duplicates_flagstat   = channel.empty()
    mark_duplicates_riker      = channel.empty()
    mark_duplicates_qualimap   = channel.empty()
    if ( enable.mark_duplicates ) {
        markdup = MARK_DUPLICATES(
            record(
                enable_stage_multiqc: false, // MultiQC runs once below, on the multiqc_files of all stages
                alignments              : alignments_to_process,
                duplicate_marker        : params.duplicate_marker,
                enable_remove_duplicates: params.enable_remove_duplicates,
                optical_distance        : params.optical_distance,
                fasta                   : fasta,
                fai                     : fai,
                enable_cram_format      : enable.cram_format,
                enable_align_qc         : enable.align_qc,
                enable_riker            : enable.riker,
                enable_qualimap         : enable.qualimap
            )
        )
        alignments_to_process      = toAlignments(markdup.alignments)
        mark_duplicates_alignments = markdup.alignments
        mark_duplicates_metrics    = markdup.metrics
        mark_duplicates_flagstat   = markdup.flagstat
        mark_duplicates_riker      = markdup.riker
        mark_duplicates_qualimap   = markdup.qualimap
        multiqc_files              = multiqc_files.mix(markdup.multiqc_files)
    }

    // Merge deduplicated library alignments to sample level
    sample_alignments = channel.empty()
    sample_flagstat   = channel.empty()
    sample_riker      = channel.empty()
    sample_qualimap   = channel.empty()
    if ( requires.merge_to_sample ) {
        merge_sample = MERGE_TO_SAMPLE(
            record(
                enable_stage_multiqc: false, // MultiQC runs once below, on the multiqc_files of all stages
                alignments        : alignments_to_process,
                level             : 'sample',
                fasta             : fasta,
                fai               : fai,
                enable_cram_format: enable.cram_format,
                enable_align_qc   : enable.align_qc,
                enable_riker      : enable.riker,
                enable_qualimap   : enable.qualimap
            )
        )
        alignments_to_process = toAlignments(merge_sample.alignments)
        sample_alignments     = merge_sample.merged
        sample_flagstat       = merge_sample.flagstat
        sample_riker          = merge_sample.riker
        sample_qualimap       = merge_sample.qualimap
        multiqc_files         = multiqc_files.mix(merge_sample.multiqc_files)
    }

    // Variant calling
    genome_chunks           = channel.empty()
    variant_calls           = channel.empty()
    mpileup                 = channel.empty()
    bcftools_stats          = channel.empty()
    vcftools_tstv_counts    = channel.empty()
    vcftools_tstv_qual      = channel.empty()
    vcftools_tstv_summary   = channel.empty()
    vcftools_relatedness2   = channel.empty()
    if ( enable.variant_calling ) {
        call_variants = CALL_VARIANTS(
            record(
                enable_stage_multiqc: false, // MultiQC runs once below, on the multiqc_files of all stages
                alignments                : alignments_to_process,
                sample_metadata           : run_sample_metadata,
                variant_caller            : params.variant_caller,
                chunk_size                : params.chunk_size,
                min_length                : params.min_length,
                callset_prefix            : params.callset_prefix,
                enable_group_samples      : requires.group_samples,
                enable_save_mpileup       : params.enable_save_mpileup,
                enable_baq                : params.enable_baq,
                enable_multiallelic_caller: params.enable_multiallelic_caller,
                enable_variants_only      : params.enable_variants_only,
                bcftools_mpileup_extra    : params.bcftools_mpileup_extra,
                bcftools_call_extra       : params.bcftools_call_extra,
                fasta                     : fasta,
                fai                       : fai,
                dict                      : dict,
                enable_variant_qc         : enable.variant_qc
            )
        )
        genome_chunks           = channel.empty().mix(call_variants.genome_chunks)
        variant_calls           = call_variants.variant_calls
        mpileup                 = call_variants.mpileup
        multiqc_files           = multiqc_files.mix(call_variants.multiqc_files)
        bcftools_stats          = call_variants.bcftools_stats
        vcftools_tstv_counts    = call_variants.vcftools_tstv_counts
        vcftools_tstv_qual      = call_variants.vcftools_tstv_qual
        vcftools_tstv_summary   = call_variants.vcftools_tstv_summary
        vcftools_relatedness2   = call_variants.vcftools_relatedness2
    }

    // MultiQC and software versions
    multiqc = MULTIQC_REPORT(
        multiqc_files,
        params.multiqc_config,
        params.multiqc_logo,
        params.multiqc_title,
        params.multiqc_methods_description,
        paramsSummaryMultiqc(paramsSummaryMap(parameters_schema: "${moduleDir}/nextflow_schema.json"))
    )

    PIPELINE_COMPLETION(params.monochrome_logs)

    publish:
    outputs_raw_read_qc                           = raw_read_qc
    outputs_input_flagstat                        = ingest.flagstat
    outputs_input_riker                           = ingest.riker
    outputs_input_qualimap                        = ingest.qualimap
    outputs_trim_reads                            = trim_reads
    outputs_read_group                            = read_group_alignments
    outputs_read_group_flagstat                   = read_group_flagstat
    outputs_read_group_riker                      = read_group_riker
    outputs_read_group_qualimap                   = read_group_qualimap
    outputs_library                               = library_alignments
    outputs_library_flagstat                      = library_flagstat
    outputs_library_riker                         = library_riker
    outputs_library_qualimap                      = library_qualimap
    outputs_mark_duplicates                       = mark_duplicates_alignments
    outputs_mark_duplicates_metrics               = mark_duplicates_metrics
    outputs_mark_duplicates_flagstat              = mark_duplicates_flagstat
    outputs_mark_duplicates_riker                 = mark_duplicates_riker
    outputs_mark_duplicates_qualimap              = mark_duplicates_qualimap
    outputs_sample                                = sample_alignments
    outputs_sample_flagstat                       = sample_flagstat
    outputs_sample_riker                          = sample_riker
    outputs_sample_qualimap                       = sample_qualimap
    outputs_alignments                            = alignments_to_process
    outputs_genome_chunks                         = genome_chunks
    outputs_variant_calls                         = variant_calls
    outputs_mpileup                               = mpileup
    outputs_call_variants_bcftools_stats          = bcftools_stats
    outputs_call_variants_vcftools_tstv_counts    = vcftools_tstv_counts
    outputs_call_variants_vcftools_tstv_qual      = vcftools_tstv_qual
    outputs_call_variants_vcftools_tstv_summary   = vcftools_tstv_summary
    outputs_call_variants_vcftools_relatedness2   = vcftools_relatedness2
    outputs_multiqc                               = multiqc.multiqc
    outputs_versions                              = multiqc.versions

}

output {

    // READ_QC
    outputs_raw_read_qc: Channel<Record> {
        path '01_input_checks/reads/fastqc'
    }
    // INGEST_BAM_OR_CRAM
    outputs_input_flagstat: Channel<Record> {
        path '01_input_checks/reads/samtools_flagstat'
    }
    outputs_input_riker: Channel<Record> {
        path '01_input_checks/reads/riker'
    }
    outputs_input_qualimap: Channel<Record> {
        path '01_input_checks/reads/qualimap'
    }
    // TRIM_READS
    outputs_trim_reads: Channel<Record> {
        path '02_read_trimming'
    }
    // ALIGN_READS
    outputs_read_group: Channel<Record> {
        path '03_read_alignment'
    }
    outputs_read_group_flagstat: Channel<Record> {
        path '03_read_alignment/qc/samtools_flagstat'
    }
    outputs_read_group_riker: Channel<Record> {
        path '03_read_alignment/qc/riker'
    }
    outputs_read_group_qualimap: Channel<Record> {
        path '03_read_alignment/qc/qualimap'
    }
    // MERGE_TO_LIBRARY
    outputs_library: Channel<Record> {
        path { aln ->
            // Includes library and platform to avoid file name collisions
            aln.alignment >> "04_merged_libraries/${aln.id}_${aln.meta.library}_${aln.meta.pl}.${aln.alignment.extension}"
            aln.index     >> "04_merged_libraries/${aln.id}_${aln.meta.library}_${aln.meta.pl}.${aln.alignment.extension}.${aln.index.extension}"
        }
    }
    outputs_library_flagstat: Channel<Record> {
        path '04_merged_libraries/qc/samtools_flagstat'
    }
    outputs_library_riker: Channel<Record> {
        path '04_merged_libraries/qc/riker'
    }
    outputs_library_qualimap: Channel<Record> {
        path '04_merged_libraries/qc/qualimap'
    }
    // MARK_DUPLICATES
    outputs_mark_duplicates: Channel<Record> {
        path '05_duplicate_processed'
    }
    outputs_mark_duplicates_metrics: Channel<Record> {
        path '05_duplicate_processed'
    }
    outputs_mark_duplicates_flagstat: Channel<Record> {
        path '05_duplicate_processed/qc/samtools_flagstat'
    }
    outputs_mark_duplicates_riker: Channel<Record> {
        path '05_duplicate_processed/qc/riker'
    }
    outputs_mark_duplicates_qualimap: Channel<Record> {
        path '05_duplicate_processed/qc/qualimap'
    }
    // MERGE_TO_SAMPLE
    outputs_sample: Channel<Record> {
        path { aln ->
            // Includes platform to avoid file name collisions
            aln.alignment >> "06_merged_samples/${aln.id}_${aln.meta.pl}.${aln.alignment.extension}"
            aln.index     >> "06_merged_samples/${aln.id}_${aln.meta.pl}.${aln.alignment.extension}.${aln.index.extension}"
        }
    }
    outputs_sample_flagstat: Channel<Record> {
        path '06_merged_samples/qc/samtools_flagstat'
    }
    outputs_sample_riker: Channel<Record> {
        path '06_merged_samples/qc/riker'
    }
    outputs_sample_qualimap: Channel<Record> {
        path '06_merged_samples/qc/qualimap'
    }
    // All alignments after the enabled merge and deduplication stages, for a pipeline that includes BioVAT. A sample
    // with nothing to merge passes through unchanged, which outputs_library and outputs_sample leave out. Their files
    // are published above, so this output is not published
    outputs_alignments: Channel<Record> {
        path 'alignments'
        enabled false
    }
    // VARIANT_CALLING
    outputs_genome_chunks: Channel<Record> {
        path '07_variant_calls/genome_chunk_bed_files'
    }
    outputs_variant_calls: Channel<Record> {
        path { call ->
            // Named from the group meta, as a single-chunk call skips BCFTOOLS_CONCAT and keeps its chunk file name
            call.vcf   >> "07_variant_calls/${call.id}.vcf.gz"
            call.index >> "07_variant_calls/${call.id}.vcf.gz.${call.index.extension}"
        }
    }
    outputs_mpileup: Channel<Record> {
        path '07_variant_calls'
    }
    outputs_call_variants_bcftools_stats: Channel<Record> {
        path '07_variant_calls/qc/bcftools_stats'
    }
    outputs_call_variants_vcftools_tstv_counts: Channel<Record> {
        path '07_variant_calls/qc/vcftools'
    }
    outputs_call_variants_vcftools_tstv_qual: Channel<Record> {
        path '07_variant_calls/qc/vcftools'
    }
    outputs_call_variants_vcftools_tstv_summary: Channel<Record> {
        path '07_variant_calls/qc/vcftools'
    }
    outputs_call_variants_vcftools_relatedness2: Channel<Record> {
        path '07_variant_calls/qc/vcftools'
    }
    // MultiQC
    outputs_multiqc: Value<Record> {
        path 'multiqc'
    }
    outputs_versions: Channel<Path> {
        path 'pipeline_info'
    }

}
