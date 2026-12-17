# Quickstart

This page gives a short overview of how to get, configure and run BioVAT.

## 1. Install the requirements

BioVAT requires Nextflow 26.10.0 or later. We highly recommend Docker or Apptainer/Singularity containers for full reproducibility; Conda is also supported. See [Requirements](setup.md#requirements).

## 2. Test your setup

The `test` profile includes a test dataset and needs no other parameters:

```bash
nextflow run NBISweden/biovat -profile test,docker
```

Replace `docker` with the profile of your container engine or Conda; see [Software profiles](configure-biovat/compute-resources.md#software-profiles).

## 3. Prepare a samplesheet

Each row describes one sequencing run of a sample library on a flowcell lane, with either raw reads (`fastq_1`, `fastq_2`) or an already-aligned BAM/CRAM file (`alignment`, together with `single_end`):

```
sample,library_id,flowcell_id,lane,platform,fastq_1,fastq_2,alignment,single_end
S1,1,AEG588A1,2,ILLUMINA,/data/AEG588A1_S1_L002_R1_001.fastq.gz,/data/AEG588A1_S1_L002_R2_001.fastq.gz,,
S7,1,AEG588A7,2,ILLUMINA,,,/data/AEG588A7_S7_L002.cram,false
```

See [Samplesheet input](configure-biovat/input-data.md#samplesheet-input) for all columns and rules. Optionally, group samples into populations for variant calling with a [sample metadata](configure-biovat/input-data.md#sample-metadata) sheet.

## 4. Create a parameter file

Copy the example parameter file [`assets/nf-params.yml`](../assets/nf-params.yml) and set at least `input` (your samplesheet), `fasta` (the reference genome) and `outdir`. Then choose the pipeline stages you want to run and set the tool parameters. See [Configure parameters](configure-biovat/parameters.md). To list all parameters and their defaults, run:

```bash
nextflow main.nf --help
```

## 5. Run the pipeline

Run BioVAT with your parameter file, a profile and a pipeline version:

```bash
nextflow run NBISweden/biovat -params-file my-params.yml -profile docker -r 0.0.1
```

Provide parameters with `-params-file` or on the command line, not with `-c`, and replace `docker` with with the profile of your container engine, Conda, or your institutional profile. See [Running the pipeline](run-biovat.md#running-the-pipeline), [Reproducibility](run-biovat.md#reproducibility) and [Configure compute resources](configure-biovat/compute-resources.md). To run a single stage of the pipeline, see [Running a stage on its own](run-biovat.md#running-a-stage-on-its-own). To restart a run from where it stopped, add [`-resume`](run-biovat.md#-resume).

## 6. Look at the results

The results are written to `results` per default, intermediate output files can be found in `work`. See [Output](output.md) for a description of the results and how to interpret them.
