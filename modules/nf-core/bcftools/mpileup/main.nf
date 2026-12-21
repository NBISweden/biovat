nextflow.enable.types = true

process BCFTOOLS_MPILEUP {
    tag "${id}"
    label 'process_medium'

    conda "${moduleDir}/environment.yml"
    container "${workflow.containerEngine in ['singularity', 'apptainer'] && !task.ext.singularity_pull_docker_container
        ? 'https://community-cr-prod.seqera.io/docker/registry/v2/blobs/sha256/91/914b9b38bbfa22c458ceee6c578fd3d70ee1bffc33d3a064b0663ed4944e7872/data'
        : 'community.wave.seqera.io/library/bcftools_htslib:1.25--130aa7603bf3bf5c'}"

    ext [
        prefix: { output_prefix ?: "${id}" },
        args: { bcftools_mpileup_args ?: '' },
        args2: { bcftools_call_args ?: '' },
        args3: { bcftools_view_args ?: '' }
    ]

    input:
    record(
        id: String,
        meta: Record?,
        bam: Path,
        index: Path?,
        intervals_mpileup: Path?,
        fasta: Path,
        fai: Path?,
        save_mpileup: Boolean,
        bcftools_mpileup_args: String?,
        bcftools_call_args: String?,
        bcftools_view_args: String?,
        output_prefix: String?
    )

    output:
    record(
        id: id,
        meta: meta,
        vcf: file("${task.ext.prefix}.{bcf,vcf}{,.gz}"),
        index: file("${task.ext.prefix}.*.{tbi,csi}", optional: true),
        stats: file("*stats.txt"),
        mpileup: file("*.mpileup.gz", optional: true)
    )

    topic:
    record(process: "${task.process}", tool: 'bcftools', version: eval("bcftools --version | sed '1!d; s/^.*bcftools //'")) >> 'versions'

    script:
    def mpileup = save_mpileup ? "| tee ${task.ext.prefix}.mpileup" : ""
    def bgzip_mpileup = save_mpileup ? "bgzip ${task.ext.prefix}.mpileup" : ""
    // -R (regions) uses the alignment index to read only the chunk. -T would read the whole alignment for every chunk
    def intervals_mpileup_cmd = intervals_mpileup ? "-R ${intervals_mpileup}" : ""
    def extension = task.ext.args3.contains("--output-type b") || task.ext.args3.contains("-Ob")
        ? "bcf.gz"
        : task.ext.args3.contains("--output-type u") || task.ext.args3.contains("-Ou")
            ? "bcf"
            : task.ext.args3.contains("--output-type z") || task.ext.args3.contains("-Oz")
                ? "vcf.gz"
                : task.ext.args3.contains("--output-type v") || task.ext.args3.contains("-Ov")
                    ? "vcf"
                    : "vcf"
    """
    echo "${id}" > sample_name.list

    bcftools \\
        mpileup \\
        --fasta-ref ${fasta} \\
        ${task.ext.args} \\
        ${bam} \\
        ${intervals_mpileup_cmd} \\
        ${mpileup} \\
        | bcftools call --output-type v ${task.ext.args2} \\
        | bcftools reheader --samples sample_name.list \\
        | bcftools view --output-file ${task.ext.prefix}.${extension} ${task.ext.args3}

    ${bgzip_mpileup}

    bcftools stats ${task.ext.prefix}.${extension} > ${task.ext.prefix}.bcftools_stats.txt
    """

    stub:
    def extension = task.ext.args3.contains("--output-type b") || task.ext.args3.contains("-Ob")
        ? "bcf.gz"
        : task.ext.args3.contains("--output-type u") || task.ext.args3.contains("-Ou")
            ? "bcf"
            : task.ext.args3.contains("--output-type z") || task.ext.args3.contains("-Oz")
                ? "vcf.gz"
                : task.ext.args3.contains("--output-type v") || task.ext.args3.contains("-Ov")
                    ? "vcf"
                    : "vcf"
    def index_extension = task.ext.args3.contains("--write-index=tbi") || task.ext.args3.contains("-W=tbi")
        ? "tbi"
        : task.ext.args3.contains("--write-index=csi") || task.ext.args3.contains("-W=csi")
            ? "csi"
            : task.ext.args3.contains("--write-index") || task.ext.args3.contains("-W")
                ? "csi"
                : ""
    def create_cmd = extension.endsWith(".gz") ? "echo '' | gzip >" : "touch"
    def create_index = extension.endsWith(".gz") && (index_extension in ["csi", "tbi"]) ? "touch ${task.ext.prefix}.${extension}.${index_extension}" : ""
    def create_mpileup = save_mpileup ? "echo '' | gzip > ${task.ext.prefix}.mpileup.gz" : ""
    """
    touch ${task.ext.prefix}.bcftools_stats.txt
    ${create_cmd} ${task.ext.prefix}.${extension}
    ${create_index}
    ${create_mpileup}
    """
}
