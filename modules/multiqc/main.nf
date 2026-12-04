nextflow.enable.types = true

/*
 * MultiQC reports over FastQC results: one per dataset and one for the run.
 * Each emits multiqc_report.html and multiqc_data/. QC must not fail the
 * pipeline, so if MultiQC finds nothing, the task emits no files.
 */

process MULTIQC_DATASET {
    label 'process_single'

    errorStrategy 'ignore'

    input:
        tuple(dataset_id: String, qc_dirs: List<Path>)

    stage:
        stageAs qc_dirs, 'multiqc_input/?/*'

    output:
        tuple(dataset_id, files("multiqc_{report.html,data}", optional: true))

    script:
    """
    multiqc --force --outdir . multiqc_input/ || {
        echo "WARNING: MultiQC found no results to aggregate" >&2
        exit 0
    }
    """

    stub:
    """
    touch multiqc_report.html
    mkdir -p multiqc_data
    touch multiqc_data/multiqc_general_stats.txt
    touch multiqc_data/multiqc_data.json
    """
}

process MULTIQC {
    label 'process_single'

    errorStrategy 'ignore'

    input:
        qc_dirs: List<Path>

    stage:
        stageAs qc_dirs, 'multiqc_input/?/*'

    output:
        files("multiqc_{report.html,data}", optional: true)

    script:
    """
    multiqc --force --outdir . multiqc_input/ || {
        echo "WARNING: MultiQC found no results to aggregate" >&2
        exit 0
    }
    """

    stub:
    """
    touch multiqc_report.html
    mkdir -p multiqc_data
    touch multiqc_data/multiqc_general_stats.txt
    touch multiqc_data/multiqc_data.json
    """
}
