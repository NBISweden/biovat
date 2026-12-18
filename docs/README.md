# Welcome to the BioVAT documentation!

BioVAT (Biodiversity Variant Analysis Toolkit) is a modular Nextflow pipeline for mapping, variant calling, data filtering and downstream analyses of population-level whole genome resequencing data.

BioVAT is not officially released yet and the documentation is still a work in progress.

## Pipeline overview

BioVAT consists of the following stages:

- Raw read quality checks - Raw read QC
- Read trimming - Adapter and quality trimming of raw reads
- Alignment - Alignment of raw or trimmed reads
- Alignment quality checks - BAM/CRAM alignment QC
- Merging readgroups per library - Readgroup alignments are merged to library level if necessary
- Deduplication - Duplicates are marked or removed from library-level alignments
- Merging libraries per sample and platform - Readgroup/library alignments are merged to sample + platform level if necessary
- Variant calling - Variants are called
- Variant call quality checks - VCF/BCF QC
- MultiQC - Aggregate report describing results and QC from the whole pipeline
- Pipeline information - Report metrics generated during the workflow execution
