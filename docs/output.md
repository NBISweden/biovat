# BioVAT: Output

## Introduction

This document describes the output produced by the pipeline. Most of the plots are taken from the MultiQC report, which summarises results at the end of the pipeline.

The directories listed below will be created in the results directory after the pipeline has finished. All paths are relative to the top-level results directory.

```
results/
├── 01_input_checks
│   └── reads
├── 02_read_trimming
├── 03_read_alignment
│   └── qc
├── 04_merged_libraries
│   └── qc
├── 05_duplicate_processed
│   └── qc
├── 06_merged_samples
│   └── qc
├── 07_variant_calls
│   ├── genome_chunk_bed_files
│   └── qc
├── multiqc
│   ├── multiqc_data
│   └── multiqc_plots
└── pipeline_info
```

## Pipeline overview

The pipeline is built using [Nextflow](https://www.nextflow.io/) and processes data using the following stages:

- [Raw read quality checks](#raw-read-qc) - Raw read QC
- [Read trimming](#read-trimming) - Adapter and quality trimming of raw reads
- [Alignment](#alignment) - Alignment of raw or trimmed reads
- [Alignment quality checks](#alignment-qc) - BAM/CRAM alignment QC
- [Merging readgroups per library](#merging-readgroups-per-library) - Readgroup alignments are merged to library level if necessary
- [Deduplication](#deduplication) - Duplicates are marked or removed from library-level alignments
- [Merging libraries per sample and platform](#merging-libraries-per-sample-and-platform) - Readgroup/library alignments are merged to sample + platform level if necessary
- [Variant calling](#variant-calling) - Variants are called
- [Variant call quality checks](#variant-qc) - VCF/BCF QC
- [MultiQC](#multiqc) - Aggregate report describing results and QC from the whole pipeline
- [Pipeline information](#pipeline-information) - Report metrics generated during the workflow execution

### Raw read QC

<details markdown="1">
<summary>Output files</summary>

- `01_input_checks/`
  - `reads/`
    - `fastqc/`
      - `*_fastqc.html`: FastQC report containing quality metrics.
      - `*_fastqc.zip`: Zip archive containing the FastQC report, tab-delimited data file and plot images.

</details>

[FastQC](http://www.bioinformatics.babraham.ac.uk/projects/fastqc/) gives general quality metrics about your sequenced reads. It provides information about the quality score distribution across your reads, per base sequence content (%A/T/G/C), adapter contamination and overrepresented sequences. For further reading and documentation see the [FastQC help pages](http://www.bioinformatics.babraham.ac.uk/projects/fastqc/Help/).

### Read trimming

<details markdown="1">
<summary>Output files</summary>

- `02_read_trimming/`
  - `*.fastp.fastq.gz`: FastQ files with trimmed reads.
  - `*.fastp.html` and `*.fastp.json`: FastP report containing quality metrics before and after trimming.
  - `*.fastp.log`: FastP run log file.

</details>

[FastP](https://github.com/opengene/fastp) provides ultrafast all-in-one preprocessing and quality control for short reads (i.e. Illumina NovaSeq, MGI) in FastQ format. For further reading and documentation see the [FastP GitHub README](https://github.com/OpenGene/fastp/blob/master/README.md).

### Alignment

<details markdown="1">
<summary>Output files</summary>

- `03_read_alignment/`
  - `*.bam`: BAM file produced when running either the `bwa-mem3` or `parabricks` aligner (sorted and read-group tagged).
  - `*.bam.csi`: CSI index written alongside the BAM output.

Running with `--enable_cram_format` will produce `.cram` and `.crai` files instead.

Samplesheet rows that supply an already-aligned `bam`/`cram` file (in place of `fastq_1`/`fastq_2`) skip this stage: the file is instead sorted, indexed, and re-encoded to match `--enable_cram_format` if needed. These read groups are not published under `03_read_alignment` (that directory holds `ALIGN_READS` output only) - they first appear once merged, deduplicated, or otherwise published downstream. Their read-group-level QC is published under `01_input_checks/reads` instead (see [Alignment QC](#alignment-qc)).

</details>

### Alignment QC

Alignment QC executes at several workflow stages. The outputs will be in the directory `qc`, nested under the respective stage results directory. For example, alignment QC on the library alignments:

At the two merging stages (`04_merged_libraries`, `06_merged_samples`), QC only runs for samples/libraries where an actual merge took place (i.e. more than one lane or library was combined). Where nothing was merged, the passed-through alignment is byte-identical to the one already QC'd at the previous stage, so no QC subfolder entry is produced for it there — see the QC output from the preceding stage instead.

Samplesheet rows supplying an already-aligned `bam`/`cram` file are QC'd once ingested (after sorting, indexing, and any format conversion), with results in `01_input_checks/reads/` (subfolders `samtools_flagstat/`, `riker/`, `qualimap/`, with the same contents as the `qc/` subfolders below).

<details markdown="1">
<summary>Output files</summary>

- `03_read_alignment/`
  - `qc/`
    - `qualimap/`
      - `<sample_name>/`
        - `genome_results.txt`: summary text file.
        - `qualimapReport.html`: a standalone HTML file that can be viewed in your web browser.
        - `css/`, `images_qualimapReport/`, `raw_data_qualimapReport/`: accessory files, standalone data and image files.
    - `riker/`
      - `*.alignment-metrics.txt`: alignment metrics.
      - `*.base-distribution-by-cycle.{pdf,txt}`: base distribution across reads.
      - `*.isize-histogram.{pdf,txt}`: insert size histogram data and image.
      - `*.isize-metrics.txt`: insert size summary table.
      - `*.mean-quality-by-cycle.{pdf,txt}`: quality distribution across reads.
      - `*.quality-score-distribution.{pdf,txt}`: sample quality distribution summary.
    - `samtools_flagstat/`
      - `*.flagstat`: samtools flagstat report per sample.

</details>

### Merging readgroups per library

<details markdown="1">
<summary>Output files</summary>

- `04_merged_libraries/`
  - `*.bam`: Merged alignment files at the library level (different readgroups of the same sample library merged together).
  - `*.bam.csi`: Index file.

These outputs are produced for a sample library sequenced across more than one lane/flowcell. A library sequenced once remains identical to the file published under `03_read_alignment`, and is thus not republished here.

Running with `--enable_cram_format` will produce `.cram` and `.crai` files instead.

</details>

### Deduplication

<details markdown="1">
<summary>Output files</summary>

- `05_duplicate_processed/`
  - `*_markdup.bam`: Library-level alignment files with duplicates marked and DT tagged (or removed, if `--enable_remove_duplicates` is set).
  - `*_markdup.bam.csi`: Index file.
  - `*_markdup.metrics`: Duplicate marking metrics, useful for discriminating between library-level issues and sequencing (PCR vs. optical duplicates). With `--duplicate_marker parabricks` the file is named `*_markdup.metrics.txt` and is in Picard format.

With `--duplicate_marker parabricks`, duplicates are marked on a GPU and cannot be removed, so `--enable_remove_duplicates` is not allowed. The Picard and Parabricks metrics share one MultiQC section.

Running with `--enable_cram_format` will produce `.cram` and `.crai` files instead.

</details>

### Merging libraries per sample and platform

<details markdown="1">
<summary>Output files</summary>

- `06_merged_samples/`
  - `*.bam`: Deduplicated alignment files merged at the sample level (multiple libraries of the same sample and sequencing platform merged together).
  - `*.bam.csi`: Index file.

These outputs are produced for a sample with more than one library on a given platform. A sample with only one library (per platform) remains identical to the file published under `05_duplicate_processed` or prior, and is thus not republished here.

Running with `--enable_cram_format` will produce `.cram` and `.crai` files instead.

</details>

### Variant calling

<details markdown="1">
<summary>Output files</summary>

- `07_variant_calls/`
  - `genome_chunk_bed_files/chunk_*.bed`: BED files listing genome regions passing `min_length` filtering, used for parallelization of variant calling.
  - `genome_chunk_bed_files/excluded_regions.tsv`: Reference regions (`chrom`, `length`) shorter than `min_length`, which were excluded from variant calling and are absent from the VCF. Header only if nothing was excluded. Counts and the excluded percentage of the reference are also shown in the "Genome chunking" table of the MultiQC report.
  - `<callset_prefix>.<platform>.<variant_caller>.vcf.gz`: Compressed VCF file with variants called across all samples of one sequencing platform (one file per platform), named after `--callset_prefix`, the platform and the caller used.
  - `*.vcf.gz.csi`: CSI index file (`.tbi` for a single-chunk `gatk` run, which skips concatenation).
  - `*.chunk_*.mpileup.bcf`: Compressed `bcftools mpileup` BCF output for all sites (the genotype likelihoods before calling), produced when running with `--enable_save_mpileup`. One file is written per genome chunk (matching `genome_chunk_bed_files/chunk_*.bed`), or per sample and genome chunk with `bcftools_single`; these are not concatenated. Note that these files can get very large.

</details>

### Variant QC

Variant QC executes at several workflow stages. The outputs will be in the directory `qc`, nested under the respective stage results directory. For example, variant QC on the raw variants:

<details markdown="1">
<summary>Output files</summary>

- `07_variant_calls/`
  - `qc/`
    - `bcftools_stats/`
      - `*.bcftools_stats.txt`: variant metrics.
    - `vcftools/`
      - `*.TsTv.summary`: summary of all Transitions and Transversions.
      - `*.relatedness2`: heatmap of pairwise sample relatedness, based on Manichaikul et al., BIOINFORMATICS 2010 (doi:10.1093/bioinformatics/btq559).
      - `*.TsTv.count`: transition to transversion ratio as a function of alternative allele count (using only bi-allelic SNPs).
      - `*.TsTv.qual`: transition to transversion ratio as a function of SNP quality threshold (using only bi-allelic SNPs).

</details>

### MultiQC

<details markdown="1">
<summary>Output files</summary>

- `multiqc/`
  - `multiqc_data/`: directory containing parsed statistics from the different tools used in the pipeline.
  - `multiqc_plots/`: directory containing static images from the report in various formats.
  - `multiqc_report.html`: a standalone HTML file that can be viewed in your web browser.

</details>

[MultiQC](http://multiqc.info) is a visualization tool that generates a single HTML report summarising all samples in your project. Most of the pipeline QC results are visualised in the report and further statistics are available in the report data directory.

Results generated by MultiQC collate pipeline QC from supported tools e.g. FastQC. The pipeline has special steps which also allow the software versions to be reported in the MultiQC output for future traceability. For more information about how to use MultiQC reports, see <http://multiqc.info>.

### Pipeline information

<details markdown="1">
<summary>Output files</summary>

- `pipeline_info/`
  - Reports generated by Nextflow, with the time of the run in the name: `execution_report_<timestamp>.html`, `execution_timeline_<timestamp>.html`, `execution_trace_<timestamp>.txt` and `pipeline_dag_<timestamp>.html`.
  - Parameters used by the pipeline run: `params_<timestamp>.json`.
  - Software versions of the run: `biovat_software_mqc_versions.yml`.

</details>

[Nextflow](https://www.nextflow.io/docs/latest/tracing.html) provides excellent functionality for generating various reports relevant to the running and execution of the pipeline. This will allow you to troubleshoot errors with the running of the pipeline, and also provide you with other information such as launch commands, run times and resource usage.
