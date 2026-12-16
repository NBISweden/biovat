# BioVAT: Documentation

Welcome to the BioVAT documentation!



- [Quickstart](usage.md)
  - A short overview of the steps to run BioVAT, with links to the detailed pages.
- [Get BioVAT](get-biovat.md)
  - Software requirements, and how to get, update and pin a version of the pipeline.
- Configure BioVAT
  - [Provide input data](configure-biovat/input-data.md)
    - The samplesheet, the sample metadata sheet and the reference genome.
  - [Configure parameters](configure-biovat/parameters.md)
    - The parameter file and the stage- and tool-specific parameters.
  - [Configure compute resources](configure-biovat/compute-resources.md)
    - Software and institutional profiles, resource requests, GPUs and containers.
- [Run BioVAT](run-biovat.md)
  - How to run the full pipeline or a single stage, and the core Nextflow arguments.
- [Output](output.md)
  - An overview of the different results produced by the pipeline and how to interpret them.
- [Contribution guidelines](CONTRIBUTING.md)
  - Describes the recommended way to contribute to BioVAT.
  - [Migration to typed records and pipeline composition](migration-typed-records.md)
    - What changed when the processes and stages were converted to records and stage pipelines, and how to chain BioVAT with another pipeline.
- [Citations](CITATIONS.md)
  - References for software implemented in BioVAT.
- [Changelog](CHANGELOG.md)
  - Lists the changes made to BioVAT with each version release.