# BioVAT contributing guidelines

Thanks for taking an interest in improving BioVAT!

This page describes the recommended way to contribute to BioVAT, based on general recommendations for nf-core pipelines, including:

- [Contribution quick start for BioVAT project members](#contribution-quick-start-for-biovat-project-members)
- [Contribution quick start for external contributions](#contribution-quick-start-for-external-contributions)
- [Architecture decisions](#architecture-decisions)
- [Pipeline contribution conventions](#pipeline-contribution-conventions)

## Contribution quick start for BioVAT project members

To contribute code to the pipeline:

- [ ] Ensure you have Nextflow, nf-core tools, and nf-test installed. See the [nf-core/tools repository](https://github.com/nf-core/tools) for instructions. Alternatively, install pixi to be able to use the `pixi.toml` provided with the pipeline.
- [ ] Check whether a GitHub [issue](https://github.com/NBISweden/biovat/issues) about your idea already exists. If an issue does not exist, create one based on the [issue template](https://github.com/NBISweden/biovat/.github/ISSUE_TEMPLATE) so that others are aware you are working on it. Tag the issue with the relevant label and milestone and assign yourself to the issue.
- [ ] Create a branch from `dev` and make your changes following [pipeline conventions](#pipeline-contribution-conventions) (if applicable) and [our Nextflow best practice recommendations](https://nbisweden.github.io/Training-Tech-shorts/posts/2025-12-11-nextflow-best-practices/)
- [ ] To fix major bugs, name your branch `patch` and follow the [patch release](#patch-release) process.
- [ ] [Lint](#lint-tests) your code with [nf-core/tools](https://github.com/nf-core/tools).
- [ ] Run and/or update tests. See [Testing](#testing) for more information.
- [ ] Update relevant documentation within the `docs/` folder, update `nextflow_schema.json` by hand ([see Parameters](#parameters)), and add relevant references to `CITATIONS.md`.
- [ ] Submit a pull request (PR) against the `dev` branch using the [pull request template](https://github.com/NBISweden/biovat/.github/PULL_REQUEST_TEMPLATE.md) and request a code review from one of the main BioVAT contributors.

If you are not used to this workflow with Git, see the [GitHub documentation](https://help.github.com/en/github/collaborating-with-issues-and-pull-requests) or [Git resources](https://try.github.io/) for more information.

## Contribution quick start for external contributions

To contribute code to the pipeline:

- [ ] Ensure you have Nextflow, nf-core tools, and nf-test installed. See the [nf-core/tools repository](https://github.com/nf-core/tools) for instructions. Alternatively, install pixi to be able to use the `pixi.toml` provided with the pipeline.
- [ ] Check whether a GitHub [issue](https://github.com/NBISweden/biovat/issues) about your idea already exists. If an issue does not exist, create one based on the [issue template](https://github.com/NBISweden/biovat/.github/ISSUE_TEMPLATE) so that others are aware you are working on it. Tag the issue with the relevant label and assign yourself to the issue.
- [ ] [Fork](https://help.github.com/en/github/getting-started-with-github/fork-a-repo) the [BioVAT repository](https://github.com/NBISweden/biovat) to your GitHub account.
- [ ] Create a branch on your forked repository and make your changes following [pipeline conventions](#pipeline-contribution-conventions) (if applicable) and [our Nextflow best practice recommendations](https://nbisweden.github.io/Training-Tech-shorts/posts/2025-12-11-nextflow-best-practices/).
- [ ] To fix major bugs, name your branch `patch` and follow the [patch release](#patch-release) process.
- [ ] [Lint](#lint-tests) your code with [nf-core/tools](https://github.com/nf-core/tools).
- [ ] Run and/or update tests. See [Testing](#testing) for more information.
- [ ] Update relevant documentation within the `docs/` folder, update `nextflow_schema.json` by hand ([see Parameters](#parameters)), and add relevant references to `CITATIONS.md`.
- [ ] Submit a pull request (PR) against the `dev` branch and request a review.

If you are not used to this workflow with Git, see the [GitHub documentation](https://help.github.com/en/github/collaborating-with-issues-and-pull-requests) or [Git resources](https://try.github.io/) for more information.

## Architecture decisions

Significant architectural or process decisions for this pipeline are recorded as GitHub issues labelled [`ADR`](https://github.com/NBISweden/biovat/issues?q=is%3Aissue+label%3AADR), using the [ADR issue template](../.github/ISSUE_TEMPLATE/adr.yml).
See [#26](https://github.com/NBISweden/biovat/issues/26) for the discussion behind this convention.

## Testing

Once you have made your changes, run the pipeline with nf-test to test them locally.
For additional information, use the `--verbose` flag to view the Nextflow console log output.

```bash
nf-test test tests/default.nf.test --profile=+docker
```

If you have added new functionality, ensure you update the test assertions in the `.nf.test` files in the `tests/` directory.
Update the snapshots with the following command:

```bash
nf-test test tests/default.nf.test --profile=+docker --update-snapshot --verbose
```

When you create a pull request with changes, GitHub Actions will run automatic tests.
Pull requests are typically reviewed when these tests are passing.

Two types of tests are typically run:

### Lint tests

We are following [nf-core guidelines](https://nf-co.re/docs/specifications/overview).
To implement these, run linting with nf-core/tools:

```bash
nf-core pipelines lint <pipeline_directory>
```

If you encounter failures or warnings, follow the linked documentation printed to screen.
For more information about linting tests, see [nf-core/tools API documentation](https://nf-co.re/docs/nf-core-tools/api_reference/latest/pipeline_lint_tests/actions_awsfulltest).

GitHub Actions will run prek to ensure the code is formatted accordingly. Run prek locally to ensure consistent code formatting:

```bash
prek run --all-files --show-diff-on-failure --color=always
```

### Pipeline tests

The BioVAT pipeline is set up with a minimal set of test data.
GitHub Actions run the pipeline on this data to ensure it runs through and exits successfully.
If there are any failures then the automated tests will fail.
These tests will be run with the latest available version of Nextflow and the minimum required version specified in the pipeline code.

### Patch release

> [!WARNING]
> Only in the unlikely event of a release that contains a critical bug.

- [ ] Create a new branch `patch` on your fork based on `upstream/main`.
- [ ] Fix the bug and use nf-core/tools to bump the version to the next semantic version, for example, `1.2.3` → `1.2.4`.
- [ ] Open a Pull Request from `patch` directly to `main` with the changes.

## Pipeline contribution conventions

We are following nf-core guidelines to write code and other contributions to make the BioVAT code and processing logic more understandable for new contributors and to ensure quality.

### Add a new pipeline stage

To contribute a new stage to the pipeline, follow these guidelines:

- [ ] Define the corresponding [input channel](#channel-naming-schemes) into your new process from the expected previous process channel.
- [ ] Install a module with nf-core/tools, or write a local module (see [default processes resource requirements](#default-processes-resource-requirements)), and add it to the target `pipelines/<stage>/main.nf`.
- [ ] Define the output channel if needed. Mix relevant files into `ch_multiqc` (if applicable).
- [ ] Add new or updated parameters to the `params` block of `main.nf` and to the `params` block of the stage in `pipelines/[stage]/main.nf` with a [default value](#parameters), and define their [type](#parameters). Prefix parameters with the tool name if they are tool-specific and exposed to the user. Prefix with `enable_` if they are booleans used to gate a stage or tool.
- [ ] Add new or updated parameters and relevant help text to `nextflow_schema.json` by hand, and check it with `nf-test test tests/schema_params.nf.test` ([see Parameters](#parameters)).
- [ ] Add validation for relevant parameters to the pipeline utilisation section of `subworkflows/local/utils_nfcore_biovat_pipeline/main.nf` subworkflow.
- [ ] Perform local tests to validate that the new code works as expected.
- [ ] If applicable, add a new test in the `tests` directory.
- [ ] Update the documentation in `docs/` as appropriate.
- [ ] [Lint](#lint-tests) the code with nf-core/tools.
- [ ] Update any diagrams or pipeline images as necessary.
- [ ] Update MultiQC config `assets/multiqc_config.yml` so relevant suffixes, file name cleanup, and module plots are in the appropriate order if applicable.
- [ ] Add a description of the output files and, if relevant, images from the MultiQC report to `docs/output.md`.

To update the minimum required Nextflow version, see the [Nextflow version bumping](#nextflow-version-bumping) section below.

### Channel naming schemes

Use the following naming schemes for channels to make the channel flow easier to understand:

- Initial process channel: `ch_output_from_<process>`
- Intermediate and terminal channels: `ch_<previousprocess>_for_<nextprocess>`

### Parameters

Parameters are declared with their type and default in the `params` block of `main.nf`, or of the stage in `pipelines/<stage>/main.nf` ([see here for the ADR](https://github.com/NBISweden/biovat/issues/61)), e.g.: `aligner: String = 'bwa-mem3'`. Parameters that only the config reads stay in `nextflow.config`.

They should also be documented in the `nextflow_schema.json` next to the `params` block, which `--help` and the parameter validation read. Edit it by hand and keep the type and default the same as in the block. `nf-core pipelines schema build` reads the parameters from `nextflow config`, which does not see a typed `params` block, so it would remove them from the schema. Do not run it. `nf-test test tests/schema_params.nf.test` fails when a schema and its `params` block differ in names, types or defaults.

Boolean parameters used to enable/disable stages, tools, or tool behaviours must be prefixed with `enable_`, for example, `enable_align`, and must be added to the record `enable` in `main.nf`. Each key of the record is the parameter name with the `enable_` prefix removed. For example, the value of the parameter `enable_align` becomes accessible in scripts via `enable.align`.

### Default processes resource requirements

If you write a local module, specify a default set of resource requirements for the process.

Sensible defaults for process resource requirements (CPUs, memory, time) should be defined in `conf/base.config`.
Specify these with generic `withLabel:` selectors, so they can be shared across multiple processes and steps of the pipeline.

Values assigned within these labels can be dynamically passed to a tool using the the `${task.cpus}` and `${task.memory}` Nextflow variables in the `script:` block of a module (see an example in the [modules repository](https://github.com/nf-core/modules/blob/bd1b6a40f55933d94b8c9ca94ec8c1ea0eaf4b82/modules/nf-core/samtools/bam2fq/main.nf#L30)).

### Nextflow version bumping

If you use a new feature from core Nextflow, bump the minimum required Nextflow version in the pipeline with:

```bash
nf-core pipelines bump-version --nextflow . <min_nf_version>
```
