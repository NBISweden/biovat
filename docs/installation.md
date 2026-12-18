# Installation

## Requirements

BioVAT requires Nextflow 26.10.0 or later. The stage pipelines in `pipelines/` and `main.nf` use typed records and pipeline composition, which earlier versions do not support. At minimum, BioVAT can be run with Nextflow and either Docker, Apptainer/Singularity or Conda installed in `$PATH`. However, we highly recommend to run the pipeline with [pixi](https://pixi.sh), a drop-in replacement for Conda, and Docker or Apptainer/Singularity containers for full pipeline reproducibility. BioVAT comes with a `pixi.toml`, see [Install with pixi](#install-with-pixi).

Some of the software implemented in BioVAT can utilize GPUs but the pipeline can also be run entirely on CPUs. See [Configure compute resources](configure-biovat/compute-resources.md) for the container, institutional and GPU profiles.

## Install with pixi

[Download and install pixi](https://pixi.sh/latest/installation/), if you haven't done so yet on your system:

```bash
curl -fsSL https://pixi.sh/install.sh | sh
```

Move to a suitable directory on your system and clone the BioVAT GitHub repository as follows:

```bash
git clone https://github.com/NBISweden/biovat.git
```

Move into the new directory and install the pixi environment: 

```bash
cd biovat && pixi install
```

<details markdown="1">
<summary>Information on pixi</summary>

- `pixi` environments are defined in a manifest file, the `pixi.toml`.
- Solved environments also have a `pixi.lock` file, which fixes the versions of all dependencies including transitive ones.
- Installed `pixi` environments are found in the hidden folder `.pixi/envs`.
- `pixi` will automatically install an environment it lacks, if implied by another command (e.g. `pixi run test-docker`).
- You can run commands in the `pixi` environment by prefixing them with `pixi run`, e.g. `pixi run nextflow -version`.
- Alternatively, you can enter the environment with `pixi shell`, similar to `conda activate <environment>`.
- To list all predefined commands (tasks), run `pixi task list`.
- To delete the environment: `rm -rf .pixi/envs/default`

</details>

<br>


## Verify your setup

The `test` profile includes a test dataset and needs no other parameters. Start a test run to confirm that the pipeline is working on your system:

```bash
pixi run nextflow run NBISweden/biovat -profile test,docker
```

Replace `docker` with the profile of your container engine or Conda; see [Software profiles](configure-biovat/compute-resources.md#software-profiles).

Alternatively, you can start the test run with `pixi run test-docker`, `pixi run test-singularity`, or `pixi run test-conda`.
