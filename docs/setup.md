## Requirements

BioVAT requires Nextflow 26.10.0 or later. The stage pipelines in `pipelines/` and `main.nf` use typed records and pipeline composition, which earlier versions do not support. BioVAT comes with a `pixi.toml` to install all required software dependencies which requires the package management tool [pixi](https://pixi.sh/), or use Conda to install Nextflow.

We highly recommend the use of Docker or Apptainer/Singularity containers for full pipeline reproducibility, however when this is not possible, Conda is also supported.

Some of the software implemented in BioVAT can utilize GPUs but the pipeline can also be run entirely on CPUs. See [Configure compute resources](configure-biovat/compute-resources.md) for the container, institutional and GPU profiles.

## Clone BioVAT

Move to a suitable directory on your system and clone the BioVAT GitHub repository as follows:

```bash
git clone https://github.com/NBISweden/biovat.git
```

## Verify your setup

The `test` profile includes a test dataset and needs no other parameters. Start a test run to confirm that the pipeline is working on your system:

```bash
nextflow run NBISweden/biovat -profile test,docker
```

If you use pixi, start the test run with `pixi run test-docker` or `pixi run nextflow run NBISweden/biovat -profile test,docker`. 

Replace `docker` with the profile of your container engine or Conda; see [Software profiles](configure-biovat/compute-resources.md#software-profiles).

## Update

When you run the pipeline with e.g. `nextflow run NBISweden/biovat -params-file assets/nf-params.yml -profile docker -r 0.0.1`, Nextflow automatically pulls the pipeline code from GitHub and stores it as a cached version. When running the pipeline after this, it will always use the cached version if available - even if the pipeline has been updated since. To make sure that you're running the latest version of the pipeline, update the cached version of the pipeline as follows:

```bash
nextflow pull NBISweden/biovat
```
