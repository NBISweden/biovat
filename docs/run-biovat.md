# Run BioVAT

## Running a stage on its own

Every stage of BioVAT is also a pipeline in `pipelines/<stage>` that can be run alone: `read_qc`, `trim_reads`, `align_reads`, `ingest_bam_or_cram`, `alignment_qc`, `merge`, `mark_duplicates`, `call_variants` and `variant_qc`. Run `nextflow run pipelines/<stage> --help` for its parameters. A stage uses the same parameter names as BioVAT (`--enable_riker`, `--enable_cram_format` and so on), with these differences:

- The reference is `--fasta`, as in BioVAT. `--fai` (and `--dict` for GATK) are given to `call_variants`; the other stages create the index from `--fasta` when they need it.
- The output directory is Nextflow's `-output-dir`, for example `-output-dir results`. A stage has no `--outdir`.
- `read_qc`, `trim_reads`, `align_reads` and `ingest_bam_or_cram` read the BioVAT samplesheet above. `alignment_qc`, `merge`, `mark_duplicates` and `call_variants` read a samplesheet of alignments with the columns `sample,library_id,platform,single_end,alignment,index`. A BioVAT samplesheet works too, if it has the `alignment` and `index` columns. Rows with FASTQ files are ignored with a single warning naming the samples.
- `variant_qc` reads a samplesheet of variant calls with the columns `id,vcf,index`.
- `merge` runs only at the level specified by `--level` (default `library`). It warns when no group has more than one alignment, and when unmerged libraries are found but `--level sample` is set.

```bash
nextflow run pipelines/alignment_qc -profile docker --samplesheet alignments.csv --level sample --fasta reference.fasta -output-dir results
```

## Running the pipeline

The typical command for running the pipeline is as follows:

```bash
nextflow run NBISweden/biovat -params-file assets/nf-params.yml -profile docker -r 0.0.1
```

This will launch the pipeline (version 0.0.1) with the `docker` configuration profile. Pipeline settings and parameters are applied as specified in `assets/nf-params.yml` as described above. See below for more information about profiles and reproducibility.

Note that the pipeline will create the following files in your working directory:

```bash
work                # Directory containing the nextflow working files
<OUTDIR>            # Finished results in specified location (defined via outdir in nf-params.yml)
.nextflow_log       # Log file from Nextflow
# Other nextflow hidden files, eg. history of pipeline runs and old logs.
```

> [!WARNING]
> Do not use `-c <file>` to specify parameters as this will result in errors. Custom config files specified with `-c` must only be used for [tuning process resource specifications](https://nf-co.re/docs/running/run-pipelines#configuring-pipelines), other infrastructural tweaks (such as output directories), or module arguments (args).

### Reproducibility

It is a good idea to specify the pipeline version when running the pipeline on your data. This ensures that a specific version of the pipeline code and software are used when you run your pipeline. If you keep using the same tag, you'll be running the same version of the pipeline, even if there have been changes to the code since.

First, go to the [BioVAT releases page](https://github.com/NBISweden/biovat/releases) and find the latest pipeline version - numeric only (eg. `1.3.1`). Then specify this when running the pipeline with `-r` (one hyphen) - eg. `-r 1.3.1`. Of course, you can switch to another version by changing the number after the `-r` flag.

This version number will be logged in reports when you run the pipeline, so that you'll know what you used when you look back in the future. For example, at the bottom of the MultiQC reports.

To further assist in reproducibility, you can use share and reuse [parameter files](#running-the-pipeline) to repeat pipeline runs with the same settings without having to write out a command with every single parameter.

> [!TIP]
> If you wish to share such profile (such as upload as supplementary material for academic publications), make sure to NOT include cluster specific paths to files, nor institutional specific profiles.

## Core Nextflow arguments

> [!NOTE]
> These options are part of Nextflow and use a _single_ hyphen (pipeline parameters use a double-hyphen)

### `-profile`

Use this parameter to choose a configuration profile. Profiles can give configuration presets for different compute environments, for example the container engine (`docker`, `singularity`, `apptainer`, ...) or an institutional cluster. For all bundled profiles, institutional profiles and GPU profiles, see [Configure compute resources](configure-biovat/compute-resources.md).

Note that multiple profiles can be loaded, for example: `-profile test,docker` - the order of arguments is important!
They are loaded in sequence, so later profiles can overwrite earlier profiles.

### `-resume`

Specify this when restarting a pipeline. Nextflow will use cached results from any pipeline stages where the inputs are the same, continuing from where it got to previously. For input to be considered the same, not only the names must be identical but the files' contents as well. For more info about this parameter, see [this blog post](https://www.nextflow.io/blog/2019/demystifying-nextflow-resume.html).

You can also supply a run name to resume a specific run: `-resume [run-name]`. Use the `nextflow log` command to show previous run names.

### `-c`

Specify the path to a specific config file (this is a core Nextflow command). See the [nf-core website documentation](https://nf-co.re/usage/configuration) for more information.

To change resource requests, request GPUs or use other containers with a custom config file, see [Configure compute resources](configure-biovat/compute-resources.md).

## Running in the background

Nextflow handles job submissions and supervises the running jobs. The Nextflow process must run until the pipeline is finished.

The Nextflow `-bg` flag launches Nextflow in the background, detached from your terminal so that the workflow does not stop if you log out of your session. The logs are saved to a file.

Alternatively, you can use `screen` / `tmux` or similar tool to create a detached session which you can log back into at a later time.
Some HPC setups also allow you to run nextflow within a cluster job submitted your job scheduler (from where it submits more jobs).

