nextflow.enable.types = true

/*
 * Metadata collection for nf-tenx2.
 *
 * CAPTURE_WORKFLOW: serializes Nextflow's workflow object to JSON (once per run)
 * GENERATE_METADATA: collates record, workflow, checksums, and metrics into
 *                    a single pipeline-metadata.json per dataset
 */

process CAPTURE_WORKFLOW {
    label 'process_single'

    input:
        workflow_json: String

    output:
        file("workflow.json")

    script:
    def escaped = workflow_json.replace("'", "'\\''")
    """
    printf '%s\\n' '${escaped}' > workflow.json
    """

    stub:
    """
    echo '{"pipeline_name":"nf-tenx2","pipeline_version":"stub"}' > workflow.json
    """
}

/*
 * Write pipeline-metadata.json for one dataset: the record (raw input JSON),
 * the workflow JSON, output and input checksums, and collected metrics.
 * Xenium has no input checksums or metrics and passes null for both.
 */
process GENERATE_METADATA {
    label 'process_single'

    input:
        tuple(dataset_id: String, record: Map, out_md5: Path, in_md5: Path?, metrics: Path?)
        workflow_json: Path

    stage:
        // Both checksum files arrive as hashes.md5.
        stageAs out_md5, 'output_checksums.md5'
        stageAs in_md5, 'input_checksums.md5'

    output:
        tuple(dataset_id, file("pipeline-metadata.json"))

    script:
    def jsonRecord = groovy.json.JsonOutput.toJson(record)
    def in_arg = in_md5 != null ? '--input-checksums input_checksums.md5' : ''
    def metrics_arg = metrics != null ? "--metrics ${metrics}" : ''
    """
    cat <<- 'HEREDOC' > rec.json
    ${jsonRecord}
    HEREDOC

    generate_metadata.py \\
        --record rec.json \\
        --workflow ${workflow_json} \\
        --out pipeline-metadata.json \\
        --output-checksums output_checksums.md5 ${in_arg} ${metrics_arg}
    """

    stub:
    """
    echo '{"metadata_schema_version":"1.3.0","record":{},"workflow":{}}' > pipeline-metadata.json
    """
}
