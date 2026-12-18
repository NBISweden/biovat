# Configure parameters

Pipeline settings and parameters can be provided on the command-line but for better reproducibility and documentation, an example parameter file is provided in `assets/nf-params.yml`.

Here, input and output options are specified, the pipeline stages are selected, and stage- and tool-specific parameters are defined.

For a full list of available parameters and their defaults, run:

```bash
pixi run nextflow main.nf --help
```

Alternatively, run `pixi run help`.

### Variant calling

Variant calling runs when `--enable_variant_calling` is set (default `true`) and needs a `--fasta`. Alignments are first merged to one per sample and platform (see [Samplesheet input](input-data.md#samplesheet-input)). Variant calling is parallelised across [genome chunks](#genome-chunking), and the per-chunk VCFs are concatenated into one multi-sample VCF per sequencing platform, published as `07_variant_calls/<callset_prefix>.<platform>.<variant_caller>.vcf.gz` (e.g. `all_samples.ILLUMINA.gatk.vcf.gz`). Platforms are never called together: for example, a run with Illumina and IonTorrent data produces two VCFs, and a sample sequenced on both appears in each.

- `--variant_caller` selects the caller: `bcftools_multisample` (default; see [BCFtools multi-sample calling](#bcftools-multi-sample-calling)) or `gatk` (see [GATK](#gatk))
- `--callset_prefix` (default `all_samples`) sets the file name prefix of the joint VCFs and their indexes; the platform and caller name are appended to it
- `--enable_variant_qc` (default `true`) runs quality checks on the final VCF

#### Genome chunking

Variant calling is parallelised over genome chunks. The reference is split into chunks of whole chromosomes/scaffolds, each up to about `--chunk_size` bp. Chromosomes are never split across chunks, so reads spanning a chunk boundary can't affect calls. As a result, chunk sizes vary.

- `--chunk_size` defaults to whichever is largest between 1) the longest chromosome or 2) 1/50 of the bp kept after `--min_length` filtering. For chromosome-level assemblies this is the longest chromosome, which gives the most chunks/parallel tasks possible. For fragmented assemblies, where the longest scaffold is small, it caps the default at around 50 chunks. The parameter can be explicitly set to reduce the number of chunks (e.g. a value at or above the total genome size forces a single chunk). A value below the longest chromosome is reset to that length.
- `--min_length` (default `1000`) excludes chromosomes/scaffolds shorter than this many bp from variant calling, so they won't appear in the VCF. Set it to `0` to keep everything. Excluded regions are listed in `07_variant_calls/genome_chunk_bed_files/excluded_regions.tsv` (next to the `chunk_*.bed` files listing the regions that were kept) and summarised in the "Genome chunking" table of the MultiQC report. If they make up more than 5% of the reference, the pipeline also prints a warning on the console.

#### BCFtools multi-sample calling

Calls all samples together with `bcftools`, first computing genotype likelihoods from the alignments (`mpileup`), then calling genotypes from them (`call`).

- `--sample_metadata` groups samples into populations during calling; see [Sample metadata](input-data.md#sample-metadata) and [`bcftools call`](#bcftools-call).

##### BCFtools mpileup

Computes the genotype likelihoods of each sample from the alignments.

- `--enable_baq` (default `false`) computes base alignment quality (BAQ).
- `--bcftools_mpileup_extra` (no default) allows users to provide custom flags in string format.
- `--enable_save_mpileup` (default `false`) also saves the intermediate `bcftools mpileup` output (BCF with genotype likelihoods for all sites), one file per genome chunk. These files can get very large.

##### BCFtools call

Calls genotypes from the likelihoods.

- `--enable_multiallelic_caller` (default `true`) uses bcftools' multiallelic caller. Set it to `false` to use the original consensus caller instead. The consensus caller cannot be combined with `--sample_metadata`.
- `--enable_variants_only` (default `true`) writes only variant sites to the VCF. Set it to `false` to write every site, including invariant ones, which makes the VCF far larger.
- `--bcftools_call_extra` (no default) allows users to provide custom flags in string format. All sites are called as diploid unless you add `--ploidy` or `--ploidy-file` here.

#### GATK

Follows the joint-calling workflow of the GATK [germline short variant discovery](https://gatk.broadinstitute.org/hc/en-us/articles/360035535932-Germline-short-variant-discovery-SNPs-Indels) Best Practices: each sample is called separately, then all samples are genotyped jointly. The reference sequence dictionary (`.dict`) that GATK needs is created automatically.

Compared with the Best Practices, which are designed for human data, no known-variant resources are used: base quality score recalibration (BQSR) is not run and no `--dbsnp` file is given.

## Custom tool arguments

<!-- TODO: update this section with BioVAT specifics -->

A pipeline might not always support every possible argument or option of a particular tool used in pipeline. Fortunately, nf-core pipelines provide some freedom to users to insert additional parameters that the pipeline does not include by default.

To learn how to provide additional arguments to a particular tool of the pipeline, please see the [customising tool arguments](https://nf-co.re/docs/running/configuration/nextflow-for-your-system#modifying-tool-arguments) section of the nf-core website.
