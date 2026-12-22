nextflow.enable.types = true

process BCFTOOLS_VIEW {
    tag "${id}"
    label 'process_medium'

    conda "${moduleDir}/environment.yml"
    container "${workflow.containerEngine in ['singularity', 'apptainer'] && !task.ext.singularity_pull_docker_container
        ? 'https://community-cr-prod.seqera.io/docker/registry/v2/blobs/sha256/91/914b9b38bbfa22c458ceee6c578fd3d70ee1bffc33d3a064b0663ed4944e7872/data'
        : 'community.wave.seqera.io/library/bcftools_htslib:1.25--130aa7603bf3bf5c'}"

    ext [
        prefix: { output_prefix ?: "${id}" },
        args: { bcftools_view_args ?: '' }
    ]

    input:
    record(
        id: String,
        meta: Record?,
        vcf: Path,
        index: Path?,
        regions: Path?,
        targets: Path?,
        samples: Path?,
        bcftools_view_args: String?,
        output_prefix: String?
    )

    output:
    record(
        id: id,
        meta: meta,
        vcf: file("${task.ext.prefix}.{bcf,vcf}{,.gz}"),
        index: file("${task.ext.prefix}.*.{csi,tbi}", optional: true)
    )

    topic:
    record(process: "${task.process}", tool: 'bcftools', version: eval("bcftools --version | sed '1!d; s/^.*bcftools //'")) >> 'versions'

    script:
    def regions_file = regions ? "--regions-file ${regions}" : ""
    def targets_file = targets ? "--targets-file ${targets}" : ""
    def samples_file = samples ? "--samples-file ${samples}" : ""
    def extension = task.ext.args.contains("--output-type b") || task.ext.args.contains("-Ob")
        ? "bcf.gz"
        : task.ext.args.contains("--output-type u") || task.ext.args.contains("-Ou")
            ? "bcf"
            : task.ext.args.contains("--output-type z") || task.ext.args.contains("-Oz")
                ? "vcf.gz"
                : task.ext.args.contains("--output-type v") || task.ext.args.contains("-Ov")
                    ? "vcf"
                    : "vcf"
    """
    bcftools view \\
        --output ${task.ext.prefix}.${extension} \\
        ${regions_file} \\
        ${targets_file} \\
        ${samples_file} \\
        ${task.ext.args} \\
        --threads ${task.cpus} \\
        ${vcf}
    """

    stub:
    def extension = task.ext.args.contains("--output-type b") || task.ext.args.contains("-Ob")
        ? "bcf.gz"
        : task.ext.args.contains("--output-type u") || task.ext.args.contains("-Ou")
            ? "bcf"
            : task.ext.args.contains("--output-type z") || task.ext.args.contains("-Oz")
                ? "vcf.gz"
                : task.ext.args.contains("--output-type v") || task.ext.args.contains("-Ov")
                    ? "vcf"
                    : "vcf"
    def index_extension = task.ext.args.contains("--write-index=tbi") || task.ext.args.contains("-W=tbi")
        ? "tbi"
        : task.ext.args.contains("--write-index=csi") || task.ext.args.contains("-W=csi")
            ? "csi"
            : task.ext.args.contains("--write-index") || task.ext.args.contains("-W")
                ? "csi"
                : ""
    def create_cmd = extension.endsWith(".gz") ? "echo '' | gzip >" : "touch"
    def create_index = extension.endsWith(".gz") && (index_extension in ["csi", "tbi"]) ? "touch ${task.ext.prefix}.${extension}.${index_extension}" : ""
    """
    ${create_cmd} ${task.ext.prefix}.${extension}
    ${create_index}
    """
}
