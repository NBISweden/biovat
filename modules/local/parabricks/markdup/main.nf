nextflow.enable.types = true

process PARABRICKS_MARKDUP {
    tag "${id}"
    label 'process_high'
    label 'process_gpu'

    container "nvcr.io/nvidia/clara/clara-parabricks:4.8.0-1"

    ext [
        prefix: { output_prefix ?: "${id}" },
        args: { parabricks_bamsort_args ?: '' },
        args2: { parabricks_markdup_args ?: '' }
    ]

    input:
    record(
        id: String,
        meta: Record?,
        alignment: Path,
        fasta: Path?,
        parabricks_bamsort_args: String?,
        parabricks_markdup_args: String?,
        output_prefix: String?
    )

    output:
    record(
        id: id,
        meta: meta,
        bam: file("*.bam", optional: true),
        cram: file("*.cram", optional: true),
        metrics: file("*.metrics.txt")
    )

    topic:
    record(process: "${task.process}", tool: 'parabricks', version: eval("pbrun version | grep -m1 '^pbrun:' | sed 's/^pbrun:[[:space:]]*//'")) >> 'versions'

    script:
    // Exit if running this module with -profile conda / -profile mamba
    if (workflow.profile.tokenize(',').intersect(['conda', 'mamba']).size() >= 1) {
        error("Parabricks module does not support Conda. Please use Docker / Singularity / Podman instead.")
    }
    def reference = fasta ? "--ref ${fasta}" : ''
    // pbrun infers the output format (BAM or CRAM) from the --out-bam filename
    // extension, so match whatever format the input alignment is in.
    def suffix    = alignment.getExtension()
    """
    # pbrun markdup requires queryname-sorted input, but the pipeline supplies
    # coordinate-sorted, indexed BAMs/CRAMs, so presort with bamsort first. The
    # intermediate is kept as BAM regardless of the final format: queryname
    # order defeats CRAM's reference-based compression, and it is deleted
    # immediately after markdup runs.
    pbrun \\
        bamsort \\
        ${reference} \\
        --in-bam ${alignment} \\
        --out-bam queryname_sorted.bam \\
        --sort-order queryname \\
        ${task.ext.args}

    # NOT passing --markdups-assume-sortorder-queryname to markdup: leaving it
    # unset keeps markdup's output equivalent to GATK MarkDuplicates run on a
    # coordinate-sorted BAM, matching the picard/samtools duplicate_marker options.
    pbrun \\
        markdup \\
        ${reference} \\
        --in-bam queryname_sorted.bam \\
        --out-bam ${task.ext.prefix}.${suffix} \\
        --out-duplicate-metrics ${task.ext.prefix}.metrics.txt \\
        ${task.ext.args2}

    rm queryname_sorted.bam
    """

    stub:
    def suffix = alignment.getExtension()
    """
    touch ${task.ext.prefix}.${suffix}
    touch ${task.ext.prefix}.metrics.txt
    """
}
