nextflow.enable.types = true

//
// Read alignment pipeline
//

include { BWAMEM3_INDEX            } from '../../modules/nf-core/bwamem3/index/main'
include { BWAMEM3_MEM              } from '../../modules/nf-core/bwamem3/mem/main'
include { BWA_INDEX                } from '../../modules/nf-core/bwa/index/main'
include { PARABRICKS_FQ2BAM        } from '../../modules/nf-core/parabricks/fq2bam/main'
include { SAMTOOLS_INDEX           } from '../../modules/nf-core/samtools/index/main'
include { workflow as ALIGNMENT_QC } from '../alignment_qc'
include { REFERENCE_VALUE          } from '../../subworkflows/local/utils_reference/main'
include { STAGE_HELP               } from '../../subworkflows/local/utils_stage_help/main'
include { checkStageInput          } from '../../subworkflows/local/utils_stage_help/main'
include { checkQualimapCram        } from '../../subworkflows/local/utils_stage_help/main'
include { readGroupMeta            } from '../../subworkflows/local/utils_nfcore_biovat_pipeline'
include { attachSingleEnd          } from '../../subworkflows/local/utils_stage_help/main'
include { sampleToRow              } from '../../subworkflows/local/utils_nfcore_biovat_pipeline'
include { MULTIQC_REPORT        } from '../../subworkflows/local/multiqc_report/main'
include { paramsSummaryMap       } from 'plugin/nf-schema'
include { paramsSummaryMultiqc   } from '../../subworkflows/nf-core/utils_nfcore_pipeline'
include { Sample                    } from '../../types/samplesheet'

record Reads {
    id        : String     // sample name
    meta      : Record     // read group information, requires library, pl, platform_unit and read_group
    reads     : List<Path> // fastq files, in order
    single_end: Boolean    // whether the reads are single-end
}

params {
    samplesheet       : Channel<Sample>? // BioVAT samplesheet (CSV). Rows with an alignment instead of fastq files are skipped
    reads             : Channel<Reads>?  // alternative to the samplesheet: reads with their meta record, from a YAML or JSON file or a calling pipeline
    aligner           : String = 'bwa-mem3' // alignment tool: bwa-mem3 or parabricks
    fasta             : Value<Path>?    // reference fasta
    fai               : Value<Path>?    // fai index of the reference fasta, needed by Riker
    enable_cram_format: Boolean = false // write CRAM instead of BAM
    enable_align_qc   : Boolean = true  // run quality checks on the alignments
    enable_riker      : Boolean = true  // run Riker during alignment QC
    enable_qualimap   : Boolean = false // run Qualimap during alignment QC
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
    STAGE_HELP(params.help, params.help_full, "${moduleDir}/nextflow_schema.json", 'nextflow run pipelines/align_reads --samplesheet samplesheet.csv --fasta genome.fa')
    checkStageInput(params.samplesheet, params.reads, 'reads')
    checkQualimapCram(params.enable_cram_format, params.enable_align_qc, params.enable_qualimap)
    reads = channel.empty()
    if ( params.samplesheet ) {
        reads = params.samplesheet
            // Every row is checked, including the ones this stage skips
            .map { sample -> sampleToRow(sample) }
            .filter { row -> row.meta.input_type == 'fastq' }
            .map { row -> record(id: row.meta.sample, meta: readGroupMeta(row.meta), reads: row.files, single_end: row.meta.single_end) }
    } else {
        reads = params.reads
    }
    if ( !params.fasta ) {
        error "Missing required parameter --fasta"
    }

    reference = REFERENCE_VALUE(params.fasta, params.fai, (params.enable_align_qc && params.enable_riker) || params.enable_cram_format)

    alignments = channel.empty()

    // Alignment
    if ( params.aligner == 'bwa-mem3' ) {
        index = BWAMEM3_INDEX(
            reference.map { ref -> record(id: ref.id, meta: null, fasta: ref.fasta, bwamem3_index_args: null, output_prefix: null) }
        )
        mem = BWAMEM3_MEM(
            reads
                .combine(index)
                .combine(reference)
                .map { fastq, idx, ref ->
                    record(
                        id              : fastq.id,
                        meta            : fastq.meta,
                        reads           : fastq.reads,
                        index           : idx.index,
                        fasta           : ref.fasta,
                        sort_bam        : true, // Enforce sorting of BAM/CRAM
                        bwamem3_mem_args: "-R '@RG\\tID:${fastq.meta.platform_unit}\\tSM:${fastq.id}\\tLB:${fastq.meta.library}\\tPU:${fastq.meta.platform_unit}\\tPL:${fastq.meta.pl}'",
                        samtools_args   : [ "--write-index", params.enable_cram_format ? "--output-fmt cram" : "" ].findAll { arg -> arg != "" }.join(" "),
                        output_prefix   : fastq.meta.read_group
                    )
                }
        )
        alignments = attachSingleEnd(mem, reads)
            .map { joined -> record(id: joined.out.id, meta: joined.out.meta, alignment: joined.out.aligned, index: joined.out.index, single_end: joined.single_end) }
    } else if ( params.aligner == 'parabricks' ) {
        // Parabricks requires BWA v0.7.x indexes
        index = BWA_INDEX(
            reference.map { ref -> record(id: ref.id, meta: null, fasta: ref.fasta, bwa_index_args: null, output_prefix: null) }
        )
        fq2bam = PARABRICKS_FQ2BAM(
            reads
                .combine(index)
                .combine(reference)
                .map { fastq, idx, ref ->
                    record(
                        id                    : fastq.id,
                        meta                  : fastq.meta,
                        single_end            : fastq.single_end,
                        reads                 : fastq.reads,
                        fasta                 : ref.fasta,
                        index                 : idx.index,
                        intervals             : null,
                        known_sites           : null,
                        known_sites_index     : null,
                        output_fmt            : params.enable_cram_format ? 'cram' : 'bam',
                        parabricks_fq2bam_args: [
                            "--read-group-sm ${fastq.id}",
                            "--read-group-lb ${fastq.meta.library}",
                            "--read-group-pl ${fastq.meta.pl}",
                            "--read-group-id-prefix ${fastq.meta.platform_unit}",
                            "--gpusort",
                            "--no-markdups",
                            "--gpuwrite"
                        ].join(" "),
                        output_prefix         : fastq.meta.read_group
                    )
                }
        )
        indexed = SAMTOOLS_INDEX(
            fq2bam.map { out -> record(id: out.id, meta: out.meta, input: out.bam ?: out.cram, samtools_index_args: '--csi') }
        )
        alignments = attachSingleEnd(fq2bam, reads)
            .map { joined -> record(key: record(id: joined.out.id, meta: joined.out.meta), id: joined.out.id, meta: joined.out.meta, alignment: joined.out.bam ?: joined.out.cram, single_end: joined.single_end) }
            .join(indexed.map { out -> record(key: record(id: out.id, meta: out.meta), index: out.index) }, by: 'key')
            .map { aln -> record(id: aln.id, meta: aln.meta, alignment: aln.alignment, index: aln.index, single_end: aln.single_end) }
    } else {
        error "Unknown aligner '${params.aligner}', expected bwa-mem3 or parabricks"
    }

    // ALIGN_READS:ALIGNMENT_QC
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
                alignments     : alignments,
                level          : 'readgroup',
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
    alignments    = alignments // record(id, meta, alignment, index, single_end)
    flagstat      = qc_flagstat
    riker         = qc_riker
    qualimap      = qc_qualimap
    multiqc_files = multiqc_files
    multiqc       = multiqc
    versions      = versions

}

output {
    alignments   : Channel<Record> { path 'alignments' }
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
