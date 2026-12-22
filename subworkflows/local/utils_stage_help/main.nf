nextflow.enable.types = true

//
// Shared pieces of the stage pipelines: the --help message and the input check.
// STAGE_HELP prints the help message of a stage pipeline and exits.
// Stage pipelines call it from their entry workflow, so --help works when a stage is run on its own.
// When the stage is included by another pipeline, help is false and nothing happens.
//

include { paramsHelp } from 'plugin/nf-schema'

workflow STAGE_HELP {

    take:
    help             : String? // show help message: true, or the name of a parameter to describe
    help_full        : Boolean // show the nested parameters too
    parameters_schema: String  // path to the JSON schema of the stage parameters
    command          : String  // an example command of the stage

    main:
    // --help false is no help, as it was when help was a Boolean
    def show_help = help != null && help != 'false'
    if ( show_help || help_full ) {
        def message = paramsHelp(
            parameter        : help == null || help in ['true', 'false'] ? null : help,
            command          : command,
            fullHelp         : help_full,
            parameters_schema: parameters_schema,
        )
        log.info message
        exit(0, '')
    }
}

//
// Check that a stage got its input from exactly one of the samplesheet or the records param (named by given_name)
//
def checkStageInput(samplesheet, given, given_name: String) {
    if ( samplesheet && given ) {
        error "Provide either --samplesheet or --${given_name}, not both"
    }
    if ( !samplesheet && !given ) {
        error "Missing required parameter --samplesheet"
    }
}

//
// Stop with a message from inside an operator closure. Nextflow reports an error raised there as "Unexpected error
// [InvocationTargetException]" and leaves the message in .nextflow.log, so the message is logged first
//
def stageError(message) {
    log.error(message)
    error message
}

//
// stageError with the red ERROR prefix of the messages about the input
//
def inputError(message) {
    stageError("\033[0;91mERROR\033[0m: ${message}")
}

//
// Log the message of the root cause of an exception caught in an operator closure, where Nextflow wraps the error
// in exceptions that have no message of their own
//
def logRootCause(e: Throwable) {
    def cause: Throwable = org.apache.commons.lang3.exception.ExceptionUtils.getRootCause(e) ?: e
    log.error(cause.getMessage())
}

//
// Check the sample, library and flowcell names and the platform of a samplesheet row, as assets/schema_input.json does
// for --input. The CSV of a stage or the channel of a pipeline is only checked for types by Nextflow, so a name with a
// space or a full stop, or a platform that is not supported, would otherwise get through. A null name is skipped
//
def checkSampleFields(sample, library_id, flowcell_id, platform) {
    checkName('Sample name', sample)
    checkName('Sequencing library ID', library_id)
    checkName('Flowcell ID', flowcell_id)
    if ( platform != null && !(platform in [ 'ILLUMINA', 'IONTORRENT', 'ONT', 'PACBIO' ]) ) {
        inputError("Sequencing platform '${platform}' must be one of the SAM specification @RG:PL values (in uppercase): ILLUMINA, IONTORRENT, ONT, PACBIO. To request support of another platform, please log a GitHub issue")
    }
}

def checkName(label, value) {
    if ( value != null && !("${value}" ==~ /^[^\s.]+$/) ) {
        inputError("${label} '${value}' cannot contain spaces or full stops")
    }
}

//
// Qualimap cannot read CRAM output, so the two cannot be enabled together
//
def checkQualimapCram(cram_format, align_qc, qualimap) {
    if ( cram_format && align_qc && qualimap ) {
        error "Qualimap cannot be run when CRAM output is enabled."
    }
}

//
// Parabricks markdup can only mark duplicates, not remove them
//
def checkParabricksMarkdup(duplicate_marker, remove_duplicates) {
    if ( duplicate_marker == 'parabricks' && remove_duplicates ) {
        stageError "The 'parabricks' duplicate marker can only mark duplicates, not remove them. Set '--enable_remove_duplicates' to false or change the '--duplicate_marker'."
    }
}

//
// The rows of an alignment stage samplesheet that have an alignment. A row with FASTQ files and no alignment is
// skipped with one warning, as the stage cannot start from reads. A row with no alignment and no FASTQ files, or an
// alignment without its index (or without single_end when the stage needs it), stops the run and says which columns
// the stage reads. Stops when no row is left
//
def alignmentRows(rows, need_single_end: Boolean) {
    def columns = 'sample,library_id,platform,single_end,alignment,index'
    def reads = rows.findAll { row -> row.alignment == null && row.fastq_1 != null }
    def kept = rows.findAll { row -> row.alignment != null || row.fastq_1 == null }
    kept.each { row ->
        if ( row.alignment == null ) {
            inputError("Sample '${row.sample}' has no alignment. This stage reads a samplesheet with the columns ${columns} (the BAM/CRAM column is called alignment)")
        }
        if ( row.index == null ) {
            inputError("The alignment of sample '${row.sample}' has no index. This stage reads a samplesheet with the columns ${columns}, and index is the .bai, .csi or .crai file of the alignment")
        }
        if ( need_single_end && row.single_end == null ) {
            inputError("Sample '${row.sample}' has no single_end. This stage reads a samplesheet with the columns ${columns}")
        }
    }
    if ( !reads.isEmpty() ) {
        log.warn("Skipping ${reads.size()} samplesheet row(s) with FASTQ files and no alignment (sample ${reads.collect { row -> row.sample }.unique().join(', ')}): this stage starts from alignments")
    }
    if ( kept.isEmpty() ) {
        inputError("The samplesheet has no row with an alignment. This stage reads a samplesheet with the columns ${columns}")
    }
    return kept
}

//
// Stop when two rows of a stage input are the same item: key returns what identifies a row (for example the sample,
// library and platform), and the message says what to do about it. Returns the rows when none repeats
//
def checkNoRepeats(rows, key, message) {
    def repeated = rows
        .groupBy { row -> key.call(row) }
        .findAll { _key, group -> group.size() > 1 }
        .collect { repeated_key, _group -> repeated_key.join(' / ') }
    if ( !repeated.isEmpty() ) {
        inputError("${message} Repeated: ${repeated.join(', ')}")
    }
    return rows
}

//
// The alignments of a merge group have one read layout. Two groups of one sample, library and platform that differ in
// single_end have the same id and meta, so attachSingleEnd would join each merged alignment with both of them.
// rows are maps or records with id, library, pl and single_end. library is null when merging to sample level.
// by_library also compares the layout of the libraries of a sample, as the merge to library level groups on the library
//
def checkMergeLayouts(rows, by_library) {
    if ( by_library ) {
        rows
            .groupBy { row -> [ row.id, row.library, row.pl ] }
            .each { key, group ->
                if ( group.collect { row -> row.single_end }.unique().size() > 1 ) {
                    inputError("Sample '${key[0]}', library '${key[1]}' mixes single-end and paired-end reads across lanes - all lanes of a library must share the same read layout.")
                }
            }
    }
    rows
        .groupBy { row -> [ row.id, row.pl ] }
        .each { key, group ->
            if ( group.collect { row -> row.single_end }.unique().size() > 1 ) {
                inputError("Sample '${key[0]}' mixes single-end and paired-end reads across its ${key[1]} libraries - all libraries of a sample sequenced on the same platform must share the same read layout.")
            }
        }
    return rows
}

//
// Processes return the id and the meta of their input, but not single_end. Put it back from the input record that
// the output belongs to: the two are matched on the id and the meta. Each element of the result is
// record(out, single_end), with out the output of the process
//
def attachSingleEnd(outputs, inputs) {
    return outputs
        .map { process_out -> record(key: record(id: process_out.id, meta: process_out.meta), out: process_out) }
        .join(inputs.map { process_in -> record(key: record(id: process_in.id, meta: process_in.meta), single_end: process_in.single_end) }, by: 'key')
        .map { joined -> record(out: joined.out, single_end: joined.single_end) }
}

//
// A CRAM can only be decoded with the reference it was made with. other_need is whether a tool of the stage needs the
// reference anyway. Both are checked for the input, so a stage given no CRAM and no such tool can run without --fasta
//
def checkReferenceForInput(alignment, fasta_given, other_need) {
    if ( !fasta_given ) {
        if ( "${alignment}".endsWith('.cram') ) {
            inputError("The CRAM '${alignment}' needs a reference fasta (--fasta) to be read")
        }
        if ( other_need ) {
            inputError("A reference fasta (--fasta) is required by the enabled tools, for example Riker and CRAM output")
        }
    }
}
