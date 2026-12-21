nextflow.enable.types = true

//
// Mark duplicates pipeline
//

include { PICARD_MARKDUPLICATES    } from '../../modules/nf-core/picard/markduplicates/main'
include { SAMTOOLS_SORMADUP        } from '../../modules/nf-core/samtools/sormadup/main'
include { PARABRICKS_MARKDUP       } from '../../modules/local/parabricks/markdup/main'
include { SAMTOOLS_INDEX           } from '../../modules/nf-core/samtools/index/main'
include { workflow as ALIGNMENT_QC } from '../alignment_qc'
include { REFERENCE_VALUE          } from '../../subworkflows/local/utils_reference/main'
include { STAGE_HELP               } from '../../subworkflows/local/utils_stage_help/main'
include { checkStageInput          } from '../../subworkflows/local/utils_stage_help/main'
include { checkSampleFields        } from '../../subworkflows/local/utils_stage_help/main'
include { alignmentRows            } from '../../subworkflows/local/utils_stage_help/main'
include { checkNoRepeats           } from '../../subworkflows/local/utils_stage_help/main'
include { checkQualimapCram        } from '../../subworkflows/local/utils_stage_help/main'
include { checkParabricksMarkdup   } from '../../subworkflows/local/utils_stage_help/main'
include { attachSingleEnd          } from '../../subworkflows/local/utils_stage_help/main'
include { stageError               } from '../../subworkflows/local/utils_stage_help/main'
include { MULTIQC_REPORT        } from '../../subworkflows/local/multiqc_report/main'
include { paramsSummaryMap       } from 'plugin/nf-schema'
include { paramsSummaryMultiqc   } from '../../subworkflows/nf-core/utils_nfcore_pipeline'
include { AlignmentSample           } from '../../types/samplesheet'

record Alignment {
    id        : String  // sample name
    meta      : Record  // read group information, requires library and pl
    alignment : Path    // BAM or CRAM file
    index     : Path    // index of the BAM or CRAM file
    single_end: Boolean // whether the reads are single-end
}

params {
    samplesheet             : Channel<AlignmentSample>? // alignments samplesheet (CSV with the columns sample, library_id, platform, single_end, alignment, index)
    alignments              : Channel<Alignment>? // alternative to the samplesheet: library alignments with their meta record, from a YAML or JSON file or a calling pipeline
    duplicate_marker        : String = 'samtools' // duplicate marking tool to use ('picard'/'samtools'/'parabricks'). Parabricks needs a GPU and only marks duplicates
    enable_remove_duplicates: Boolean = false    // remove alignments identified as duplicates (else mark them)
    optical_distance        : Integer = 100       // maximum pixel distance for optical duplicates
    fasta                   : Value<Path>?        // reference fasta
    fai                     : Value<Path>?        // fai index of the reference fasta, needed for CRAM output and Riker
    enable_cram_format      : Boolean = false     // write CRAM instead of BAM
    enable_align_qc         : Boolean = true      // run alignment QC on the deduplicated alignments
    enable_riker            : Boolean = true      // run Riker in the alignment QC
    enable_qualimap         : Boolean = false     // run Qualimap in the alignment QC
    enable_stage_multiqc       : Boolean = true // run MultiQC on the files of this stage. A calling pipeline that runs MultiQC on the files of all its stages sets it to false. multiqc_files is emitted either way
    multiqc_config             : Path?
    multiqc_title              : String?
    multiqc_logo               : Path?
    multiqc_methods_description: Path?
    help                    : String? = null
    help_full               : Boolean = false
}

workflow {

    main:
    STAGE_HELP(params.help, params.help_full, "${moduleDir}/nextflow_schema.json", 'nextflow run pipelines/mark_duplicates --samplesheet alignments.csv --fasta reference.fasta')
    checkStageInput(params.samplesheet, params.alignments, 'alignments')
    checkQualimapCram(params.enable_cram_format, params.enable_align_qc, params.enable_qualimap)
    checkParabricksMarkdup(params.duplicate_marker, params.enable_remove_duplicates)
    alignments = channel.empty()
    if ( params.samplesheet ) {
        alignments = params.samplesheet.toList().flatMap { rows -> alignmentRows(rows, true) }.map { row ->
            checkSampleFields(row.sample, row.library_id, null, row.platform)
            if ( row.library_id == null ) {
                stageError "Marking duplicates needs a library_id for every row of the samplesheet (missing for sample '${row.sample}')"
            }
            record(id: row.sample, meta: record(library: row.library_id, pl: row.platform) as Record, alignment: row.alignment, index: row.index, single_end: row.single_end)
        }
    } else {
        alignments = params.alignments
    }
    // Duplicates are marked per library, so a library is one alignment. The samplesheet has no read group columns
    alignments = alignments.toList().flatMap { rows ->
        checkNoRepeats(rows, { row -> [ row.id, row.meta.library, row.meta.pl ] }, "Marking duplicates needs one alignment per library. Merge the alignments of a library first (the merge stage).")
    }
    reference = REFERENCE_VALUE(params.fasta, params.fai, (params.enable_align_qc && params.enable_riker) || params.enable_cram_format)

    markdup_alignments = channel.empty()
    markdup_metrics    = channel.empty()
    if ( params.duplicate_marker == 'picard' ) {
        picard = PICARD_MARKDUPLICATES(
            alignments
                .combine(reference)
                .map { aln, ref ->
                    record(
                        id                        : aln.id,
                        meta                      : aln.meta,
                        reads                     : aln.alignment,
                        fasta                     : ref.fasta,
                        fai                       : ref.fai,
                        picard_markduplicates_args: [
                            // Always report optical metrics, tag the BAM if retaining duplicates
                            params.enable_remove_duplicates ? '--REMOVE_DUPLICATES true' : '--TAGGING_POLICY All',
                            "--OPTICAL_DUPLICATE_PIXEL_DISTANCE ${params.optical_distance}"
                        ].join(' '),
                        output_prefix             : "${aln.id}_${aln.meta.library}_${aln.meta.pl}_markdup"
                    )
                }
        )
        indexed = SAMTOOLS_INDEX(
            picard.map { out -> record(id: out.id, meta: out.meta, input: out.bam ?: out.cram, samtools_index_args: '--csi') }
        )
        markdup_alignments = picard
            .map { out -> record(key: record(id: out.id, meta: out.meta), id: out.id, meta: out.meta, alignment: out.bam ?: out.cram) }
            .join(indexed.map { out -> record(key: record(id: out.id, meta: out.meta), index: out.index) }, by: 'key')
            .map { aln -> record(id: aln.id, meta: aln.meta, alignment: aln.alignment, index: aln.index) }
        markdup_metrics    = picard.map { out -> record(meta: out.meta, metrics: out.metrics) }
    } else if ( params.duplicate_marker == 'samtools' ) {
        sormadup = SAMTOOLS_SORMADUP(
            alignments
                .combine(reference)
                .map { aln, ref ->
                    record(
                        id                   : aln.id,
                        meta                 : aln.meta,
                        input                : aln.alignment,
                        fasta                : ref.fasta,
                        fai                  : ref.fai,
                        samtools_cat_args    : null,
                        samtools_collate_args: null,
                        samtools_fixmate_args: null,
                        samtools_sort_args   : null,
                        samtools_markdup_args: [
                            params.enable_remove_duplicates ? '-r' : '',
                            params.enable_cram_format ? '--output-fmt cram' : '',
                            // Always report optical metrics, BAM tagging is automatic
                            "-d ${params.optical_distance}",
                            '--write-index'
                        ].findAll { arg -> arg != '' }.join(' '),
                        output_prefix        : "${aln.id}_${aln.meta.library}_${aln.meta.pl}_markdup"
                    )
                }
        )
        markdup_alignments = sormadup.map { out ->
            record(id: out.id, meta: out.meta, alignment: out.bam ?: out.cram, index: out.csi ?: out.crai)
        }
        markdup_metrics    = sormadup.map { out -> record(meta: out.meta, metrics: out.metrics) }
    } else if ( params.duplicate_marker == 'parabricks' ) {
        parabricks = PARABRICKS_MARKDUP(
            alignments
                .combine(reference)
                .map { aln, ref ->
                    record(
                        id                     : aln.id,
                        meta                   : aln.meta,
                        alignment              : aln.alignment,
                        fasta                  : ref.fasta,
                        parabricks_bamsort_args: [
                            '--gpusort',
                            '--gpuwrite'
                        ].join(' '),
                        parabricks_markdup_args: [
                            "--optical-duplicate-pixel-distance ${params.optical_distance}",
                            '--gpusort',
                            '--gpuwrite'
                        ].join(' '),
                        output_prefix          : "${aln.id}_${aln.meta.library}_${aln.meta.pl}_markdup"
                    )
                }
        )
        indexed = SAMTOOLS_INDEX(
            parabricks.map { out -> record(id: out.id, meta: out.meta, input: out.bam ?: out.cram, samtools_index_args: '--csi') }
        )
        markdup_alignments = parabricks
            .map { out -> record(key: record(id: out.id, meta: out.meta), id: out.id, meta: out.meta, alignment: out.bam ?: out.cram) }
            .join(indexed.map { out -> record(key: record(id: out.id, meta: out.meta), index: out.index) }, by: 'key')
            .map { aln -> record(id: aln.id, meta: aln.meta, alignment: aln.alignment, index: aln.index) }
        markdup_metrics    = parabricks.map { out -> record(meta: out.meta, metrics: out.metrics) }
    } else {
        error "Unknown duplicate marker '${params.duplicate_marker}', expected picard, samtools or parabricks"
    }

    // The marked alignment gets its single_end back from the alignment it came from
    marked_alignments = attachSingleEnd(markdup_alignments, alignments)
        .map { joined -> record(id: joined.out.id, meta: joined.out.meta, alignment: joined.out.alignment, index: joined.out.index, single_end: joined.single_end) }

    // MARK_DUPLICATES:ALIGNMENT_QC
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
                alignments     : marked_alignments,
                level          : 'markdup',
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

    multiqc_files = qc_multiqc_files.mix(markdup_metrics.map { dup_metrics -> dup_metrics.metrics })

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
    alignments    = marked_alignments  // record(id, meta, alignment, index, single_end)
    metrics       = markdup_metrics    // record(meta, metrics)
    flagstat      = qc_flagstat
    riker         = qc_riker
    qualimap      = qc_qualimap
    multiqc_files = multiqc_files
    multiqc       = multiqc
    versions      = versions

}

output {
    alignments   : Channel<Record> { path 'alignments' }
    metrics      : Channel<Record> { path 'metrics' }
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
