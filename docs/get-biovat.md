# Get BioVAT

## Requirements

BioVAT requires Nextflow 26.10.0 or later. The stage pipelines in `pipelines/` and `main.nf` use typed records and pipeline composition, which earlier versions do not support.

We highly recommend the use of Docker or Apptainer/Singularity containers for full pipeline reproducibility, however when this is not possible, Conda is also supported.

Some of the software implemented in BioVAT can utilize GPUs but the pipeline can also be run entirely on CPUs. See [Configure compute resources](configure-biovat/compute-resources.md) for the container, institutional and GPU profiles.


### Get and update the pipeline

Move to the BioVAT Github repository and clone it to your system as follows:

```bash
git clone https://github.com/NBISweden/biovat.git
```

When you run the pipeline with e.g. `nextflow run NBISweden/biovat -params-file assets/nf-params.yml -profile docker -r 0.0.1`, Nextflow automatically pulls the pipeline code from GitHub and stores it as a cached version. When running the pipeline after this, it will always use the cached version if available - even if the pipeline has been updated since. To make sure that you're running the latest version of the pipeline, update the cached version of the pipeline as follows:

```bash
nextflow pull NBISweden/biovat
```
