# BioVAT: Documentation

Welcome to the BioVAT documentation!



- [Quickstart](usage.md)
  - A short overview of the steps to run BioVAT, with links to the detailed pages.
- [Get BioVAT](01-get-biovat.md)
  - Software requirements, and how to get, update and pin a version of the pipeline.
- Configure BioVAT
  - [Provide input data](02-configure-biovat/input-data.md)
    - The samplesheet, the sample metadata sheet and the reference genome.
  - [Configure parameters](02-configure-biovat/parameters.md)
    - The parameter file and the stage- and tool-specific parameters.
- [Run BioVAT](03-run-biovat.md)
  - How to run the full pipeline or a single stage, the core Nextflow arguments and custom configuration.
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