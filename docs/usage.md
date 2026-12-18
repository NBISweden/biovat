# Quick start

## Local or HPC installation

1. [Install Pixi](https://pixi.sh/latest/installation/): `curl -fsSL https://pixi.sh/install.sh | sh`
2. Clone the BioVAT repository: `git clone https://github.com/NBISweden/biovat.git`
3. Run `cd biovat && pixi install`

## Verify your setup

- To run a test with the provided test dataset using Docker: `pixi run test-docker`
- Or using Singularity: `pixi run test-singularity`
- Or using Conda: `pixi run test-conda`

See [Verify your setup](install.md#verify-your-setup).

## Run BioVAT with your own data

### Prepare a samplesheet

Prepare a samplesheet with your input data that looks as follows:

`samplesheet.csv`:

```csv
sample,library_id,flowcell_id,lane,platform,fastq_1,fastq_2,alignment,single_end
SAMPLE_1,1,AEG588A1,2,ILLUMINA,/path/to/AEG588A1_S1_L002_R1_001.fastq.gz,/path/to/AEG588A1_S1_L002_R2_001.fastq.gz,,
SAMPLE_2,1,AEG588A2,2,ILLUMINA,,,/path/to/AEG588A2_S2_L002.bam,false
```

Each row represents a set of paired-end FASTQ files generated from a specific sample library and run on a specific flowcell lane. A row can instead supply an already-aligned BAM/CRAM file via the `alignment` column, in which case `single_end` must also be set. See [Samplesheet](configure.md#samplesheet) for all columns and rules, and the example sheet [`assets/samplesheet.csv`](https://github.com/NBISweden/biovat/blob/dev/assets/samplesheet.csv).

### Optional: prepare a sample metadata sheet

Per-sample information, such as population, goes in a separate samplesheet with one row per sample, passed via `--sample_metadata`. When provided with variant calling enabled and `--variant_caller bcftools_multisample`, samples are grouped into populations for variant calling; see [Sample metadata](configure.md#sample-metadata) and the example sheet [`assets/sample_metadata.csv`](https://github.com/NBISweden/biovat/blob/dev/assets/sample_metadata.csv).

`sample_metadata.csv`:

```csv
sample,population
SAMPLE_1,popA
SAMPLE_2,popB
```

### Create a parameter file

Create a parameter file for your run based on the example file [`assets/nf-params.yml`](https://github.com/NBISweden/biovat/blob/dev/assets/nf-params.yml) and fill out all relevant parameters. The example file points to the test dataset, so at least replace `input` (your samplesheet) and `fasta` (the reference genome FASTA file), and check `outdir` (the output directory). Then choose the pipeline stages you want to run (the `enable_*` parameters) and set the tool parameters; see [Configure parameters](configure.md#configure-parameters).

To list all parameters and their defaults, run `pixi run help`, which runs `nextflow main.nf --help`.

### Run the pipeline

From the `biovat` directory, run:

```bash
pixi run nextflow main.nf \
   -profile <docker/singularity/apptainer/conda/...> \
   -params-file my-run-params.yml
```

Choose a profile for your container engine or Conda, or an [institutional profile](configure.md#institutional-profiles) for your cluster; see [Configure compute resources](configure.md#configure-compute-resources).

> [!WARNING]
> Provide pipeline parameters on the command line or with the Nextflow `-params-file` option. Custom config files, such as those given with the Nextflow [`-c`](run-biovat.md#-c) option, can be used for any configuration _**except for parameters**_.

To restart a run from where it stopped, add [`-resume`](run-biovat.md#-resume). To run a single stage of the pipeline, see [Run a pipeline stage on its own](run-biovat.md#run-a-pipeline-stage-on-its-own).

### Look at the results

The results are written to the directory set with `outdir`, and intermediate files to the Nextflow `work` directory in the directory you launched the pipeline from; see [Run the pipeline](run-biovat.md#run-the-pipeline). See [Output](output.md) for a description of the results and how to interpret them.
