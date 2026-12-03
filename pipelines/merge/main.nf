nextflow.enable.types = true

//
// Merge pipeline: merges alignments to library level or to sample level
//

include { SAMTOOLS_MERGE           } from '../../modules/nf-core/samtools/merge/main'
include { workflow as ALIGNMENT_QC } from '../alignment_qc'
include { REFERENCE_VALUE          } from '../../subworkflows/local/utils_reference/main'
include { STAGE_HELP               } from '../../subworkflows/local/utils_stage_help/main'
include { checkStageInput          } from '../../subworkflows/local/utils_stage_help/main'
include { checkSampleFields        } from '../../subworkflows/local/utils_stage_help/main'
include { alignmentRows            } from '../../subworkflows/local/utils_stage_help/main'
include { checkReferenceForInput   } from '../../subworkflows/local/utils_stage_help/main'
include { checkQualimapCram        } from '../../subworkflows/local/utils_stage_help/main'
include { attachSingleEnd          } from '../../subworkflows/local/utils_stage_help/main'
include { checkMergeLayouts        } from '../../subworkflows/local/utils_stage_help/main'
include { stageError               } from '../../subworkflows/local/utils_stage_help/main'
include { MULTIQC_REPORT        } from '../../subworkflows/local/multiqc_report/main'
include { paramsSummaryMap       } from 'plugin/nf-schema'
include { paramsSummaryMultiqc   } from '../../subworkflows/nf-core/utils_nfcore_pipeline'
include { AlignmentSample           } from '../../types/samplesheet'

record Alignment {
    id        : String  // sample name
    meta      : Record  // read group information, requires pl (and library to merge at library level)
    alignment : Path    // BAM or CRAM file
    index     : Path    // index of the BAM or CRAM file
    single_end: Boolean // whether the reads are single-end
}

params {
    samplesheet       : Channel<AlignmentSample>? // alignments samplesheet (CSV with the columns sample, library_id, platform, single_end, alignment, index)
    alignments        : Channel<Alignment>? // alternative to the samplesheet: alignments with their meta record, from a YAML or JSON file or a calling pipeline
    level             : String = 'library'  // merge level, controls grouping and QC prefix ('library'/'sample')
    fasta             : Value<Path>?        // reference fasta, needed for CRAM output
    fai               : Value<Path>?        // fai index of the reference fasta, needed for CRAM output and Riker
    enable_cram_format: Boolean = false    // write CRAM instead of BAM
    enable_align_qc   : Boolean = true      // run alignment QC on the merged alignments
    enable_riker      : Boolean = true      // run Riker in the alignment QC
    enable_qualimap   : Boolean = false     // run Qualimap in the alignment QC
    enable_stage_multiqc       : Boolean = true // run MultiQC on the files of this stage. A calling pipeline that runs MultiQC on the files of all its stages sets it to false. multiqc_files is emitted either way
    multiqc_config             : Path?
    multiqc_title              : String?
    multiqc_logo               : Path?
    multiqc_methods_description: Path?
    help              : String? = null
    help_full         : Boolean = false
}

workflow {

    main:
    STAGE_HELP(params.help, params.help_full, "${moduleDir}/nextflow_schema.json", 'nextflow run pipelines/merge --samplesheet alignments.csv --level library --fasta reference.fasta')
    if ( !(params.level in [ 'library', 'sample' ]) ) {
        error "Unknown merge level '${params.level}', expected library or sample"
    }
    checkStageInput(params.samplesheet, params.alignments, 'alignments')
    checkQualimapCram(params.enable_cram_format, params.enable_align_qc, params.enable_qualimap)
    alignments = channel.empty()
    if ( params.samplesheet ) {
        alignments = params.samplesheet.toList().flatMap { rows -> alignmentRows(rows, true) }.map { row ->
            checkSampleFields(row.sample, row.library_id, null, row.platform)
            if ( params.level == 'library' && row.library_id == null ) {
                stageError "Merging to library level needs a library_id for every row of the samplesheet (missing for sample '${row.sample}')"
            }
            record(id: row.sample, meta: record(library: row.library_id, pl: row.platform) as Record, alignment: row.alignment, index: row.index, single_end: row.single_end)
        }
    } else {
        alignments = params.alignments
    }
    // A merge group is one read layout. A library of single-end and paired-end lanes is two groups with the same id and meta
    alignments = alignments.toList().flatMap { rows ->
        checkMergeLayouts(
            rows.collect { aln -> [ id: aln.id, library: params.level == 'sample' ? null : aln.meta.library, pl: aln.meta.pl, single_end: aln.single_end ] },
            params.level == 'library'
        )
        rows
    }
    alignments = alignments.map { aln ->
        checkReferenceForInput(aln.alignment, params.fasta != null, false)
        aln
    }
    reference = REFERENCE_VALUE(params.fasta, params.fai, (params.enable_align_qc && params.enable_riker) || params.enable_cram_format)

    // Group on the requested level (dropping flowcell, lane, read group, platform unit and input type),
    // then branch to enable merge skipping (singletons).
    grouped = alignments
        .map { aln ->
            // library is dropped (null) when merging libraries to sample level
            def group_key = record(
                id        : aln.id,
                library   : params.level == 'sample' ? null : aln.meta.library,
                pl        : aln.meta.pl,
                single_end: aln.single_end
            )
            tuple(group_key, aln)
        }
        .groupBy()
        .map { group_key, alns ->
            // groupBy order reflects non-deterministic arrival timing.
            // sort by filename so SAMTOOLS_MERGE always stages in the same subdirectories.
            // (samtools merge breaks position ties using input file order)
            tuple(group_key, alns.toSorted { a, b -> a.alignment.name <=> b.alignment.name })
        }
    // At sample level, a library with several alignment files means library merging was not done first: the full pipeline
    // merges libraries and marks duplicates per library before merging to sample
    if ( params.level == 'sample' ) {
        alignments.toList().subscribe { rows ->
            def unmerged = rows
                .findAll { aln -> aln.meta.library != null }
                .countBy { aln -> [ aln.id, aln.meta.library, aln.meta.pl ] }
                .findAll { _key, count -> count > 1 }
                .keySet()
                .collect { key -> "${key[0]} (library ${key[1]})" }
                .unique()
            if ( unmerged ) {
                log.warn "Merging to sample level, but some libraries have not been merged. Multiple alignment files were found for: ${unmerged.join(', ')}.\nThe recommended order of operations is library merging, duplicate marking, and then sample merging."
            }
        }
    }
    // A warning when run on its own with a samplesheet. In the full pipeline, single-library data is normal, so it is an info line
    grouped.toList().subscribe { groups ->
        if ( groups && groups.every { _group_key, alns -> alns.size() == 1 } ) {
            def message = "Nothing to merge at level '${params.level}': every ${params.level} has a single alignment file."
            if ( params.samplesheet ) {
                log.warn message
            } else {
                log.info message
            }
        }
    }
    to_merge = grouped.filter { _group_key, alns -> alns.size() > 1 }
    skipped  = grouped
        .filter { _group_key, alns -> alns.size() == 1 }
        .map { group_key, alns -> record(id: group_key.id, meta: record(library: group_key.library, pl: group_key.pl), alignment: alns[0].alignment, index: alns[0].index, single_end: group_key.single_end) }

    // Merge alignments
    merged = SAMTOOLS_MERGE(
        to_merge
            .combine(reference)
            .map { group_key, alns, ref ->
                record(
                    id                 : group_key.id,
                    meta               : record(library: group_key.library, pl: group_key.pl),
                    input_files        : alns.collect { aln -> aln.alignment }.toList(),
                    index_files        : alns.collect { aln -> aln.index }.toList(),
                    // The reference is needed to read CRAM input and to write CRAM output
                    fasta              : ref.fasta,
                    fai                : ref.fai,
                    gzi                : null,
                    index_format       : params.enable_cram_format ? 'crai' : 'csi',
                    samtools_merge_args: null,
                    output_prefix      : params.level == 'sample'
                        ? "${group_key.id}_${group_key.pl}"
                        : "${group_key.id}_${group_key.library}_${group_key.pl}"
                )
            }
    )

    // Merged alignments with their indexes, for alignment QC and publishing.
    // The merged alignment gets its single_end back from its group, which holds alignments of one layout
    groups = grouped.map { group_key, _alns -> record(id: group_key.id, meta: record(library: group_key.library, pl: group_key.pl), single_end: group_key.single_end) }
    merged_alignments = attachSingleEnd(merged, groups)
        .map { joined -> record(id: joined.out.id, meta: joined.out.meta, alignment: joined.out.cram ?: joined.out.bam, index: joined.out.index, single_end: joined.single_end) }

    // MERGE:ALIGNMENT_QC — only for alignments that were actually merged; a skipped singleton is
    // byte-identical to the pre-merge alignment already QC'd upstream
    qc_flagstat      = channel.empty()
    qc_riker         = channel.empty()
    qc_qualimap      = channel.empty()
    qc_multiqc_files = channel.empty()
    if ( params.enable_align_qc ) {
        // The reference has its fai index when this stage needed it. Pass it on, so that it is not created twice
        qc_fai = params.fai
        if ( params.enable_riker || params.enable_cram_format ) {
            qc_fai = reference.map { ref -> ref.fai }
        }
        alignment_qc = ALIGNMENT_QC(
            record(
                enable_stage_multiqc: false,
                alignments     : merged_alignments,
                level          : params.level,
                fasta          : params.fasta,
                fai            : qc_fai,
                enable_riker   : params.enable_riker,
                enable_qualimap: params.enable_qualimap
            )
        )
        qc_flagstat      = alignment_qc.flagstat
        qc_riker         = alignment_qc.riker
        qc_qualimap      = alignment_qc.qualimap
        qc_multiqc_files = alignment_qc.multiqc_files
    }

    multiqc_files = qc_multiqc_files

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
    alignments    = merged_alignments.mix(skipped) // full set (merged + passthrough), for downstream processing
    merged        = merged_alignments              // merged only, for publishing
    flagstat      = qc_flagstat
    riker         = qc_riker
    qualimap      = qc_qualimap
    multiqc_files = multiqc_files
    multiqc       = multiqc
    versions      = versions

}

output {
    alignments   : Channel<Record> { path 'alignments' }
    merged       : Channel<Record> { path 'merged' }
    flagstat     : Channel<Record> { path 'flagstat' }
    riker        : Channel<Record> { path 'riker' }
    qualimap     : Channel<Record> { path 'qualimap' }
    multiqc_files: Channel<Path> {
        path 'multiqc_files'
        enabled !params.enable_stage_multiqc // published only when the stage report is off, for a MultiQC run of your own
    }
    multiqc      : Channel<Record> { path 'multiqc' }
    versions     : Channel<Path> { path 'pipeline_info' }
}
