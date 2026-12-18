# NBISweden/biovat

[![GitHub Actions CI Status](https://github.com/NBISweden/biovat/actions/workflows/nf-test.yml/badge.svg)](https://github.com/NBISweden/biovat/actions/workflows/nf-test.yml)
[![Cite with Zenodo](http://img.shields.io/badge/DOI-10.5281/zenodo.XXXXXXX-1073c8?labelColor=000000)](https://doi.org/10.5281/zenodo.XXXXXXX)

[![Nextflow](https://img.shields.io/badge/version-%E2%89%A526.10.6-green?style=flat&logo=nextflow&logoColor=white&color=%230DC09D&link=https%3A%2F%2Fnextflow.io)](https://www.nextflow.io/)
[![run with conda](http://img.shields.io/badge/run%20with-conda-3EB049?labelColor=000000&logo=anaconda)](https://docs.conda.io/en/latest/)
[![run with docker](https://img.shields.io/badge/run%20with-docker-0db7ed?labelColor=000000&logo=docker)](https://www.docker.com/)
[![run with singularity](https://img.shields.io/badge/run%20with-singularity-1d355c.svg?labelColor=000000)](https://sylabs.io/docs/)

## Introduction

`BioVAT` (Biodiversity Variant Analysis Toolkit) is a modular Nextflow pipeline for mapping, variant calling, data filtering and downstream analyses of population-level whole genome resequencing data.

<p align="center">
  <img src="assets/biovat_overview_application.png" alt="BioVAT" width="500">
</p>

## Documentation

The BioVAT documentation can be found on https://nbisweden.github.io/biovat

## Credits

BioVAT was originally written by Verena Kutschera, Mahesh Binzer-Panchal, Cormac Kinsella, André Soares, Jason Hill, Lorena Ament, Per Unneberg, Tomas Larsson, and Lucile Soler.

We thank the following people for their extensive assistance in the development of this pipeline:

Filip Thörn  
Henrik Lantz  
Jacob Höglund  
Jesper Boman  
José Cerca  
Mafalda Ferreira  
Niclas Backström

## Contributions and Support

If you would like to contribute to this pipeline, please see the [contributing guidelines](docs/CONTRIBUTING.md).

## Citations

<!-- TODO nf-core: Add citation for pipeline after first release. Uncomment lines below and update Zenodo doi and badge at the top of this file. -->
<!-- If you use NBISweden/biovat for your analysis, please cite it using the following doi: [10.5281/zenodo.XXXXXX](https://doi.org/10.5281/zenodo.XXXXXX) -->

<!-- TODO nf-core: Add bibliography of tools and data used in your pipeline -->

An extensive list of references for the tools used by the pipeline can be found in the [`CITATIONS.md`](CITATIONS.md) file.

This pipeline uses code and infrastructure developed and maintained by the [nf-core](https://nf-co.re) community, reused here under the [MIT license](https://github.com/nf-core/tools/blob/main/LICENSE).

> **The nf-core framework for community-curated bioinformatics pipelines.**
>
> Philip Ewels, Alexander Peltzer, Sven Fillinger, Harshil Patel, Johannes Alneberg, Andreas Wilm, Maxime Ulysse Garcia, Paolo Di Tommaso & Sven Nahnsen.
>
> _Nat Biotechnol._ 2020 Feb 13. doi: [10.1038/s41587-020-0439-x](https://dx.doi.org/10.1038/s41587-020-0439-x).
