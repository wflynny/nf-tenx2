nextflow.enable.types = true

include { calc_localmem } from "../utils"

process XENIUMRANGER_RESEGMENT {

    label 'process_high'

    module task.executor == 'local' ? '' : "xeniumranger/${record.pipeline.tool_version}"

    input:
        record: Map

    output:
        results = tuple(record, file("xenium-reseg"))

    script:
    def localmem  = calc_localmem(task.memory)
    def datasetId = record.pipeline.dataset_id
    def rec_json = groovy.json.JsonOutput.toJson(record)
    """
    # tenx_cli.json md5: ${task.ext.tenx_rules_md5}
    run_10x.py --tool xeniumranger-resegment --cpus ${task.cpus} --mem ${localmem} > 10x_command.sh <<- 'HEREDOC'
    ${rec_json}
    HEREDOC
    cat 10x_command.sh
    bash 10x_command.sh

    mkdir -p xenium-reseg
    mv ${datasetId}/outs/* xenium-reseg/
    """

    stub:
    def localmem = calc_localmem(task.memory)
    def rec_json = groovy.json.JsonOutput.toJson(record)
    """
    # tenx_cli.json md5: ${task.ext.tenx_rules_md5}
    run_10x.py --tool xeniumranger-resegment --cpus ${task.cpus} --mem ${localmem} > 10x_command.sh <<- 'HEREDOC'
    ${rec_json}
    HEREDOC
    cat 10x_command.sh

    mkdir -p xenium-reseg
    touch xenium-reseg/cells.zarr.zip
    touch xenium-reseg/cell_boundaries.parquet
    touch xenium-reseg/nucleus_boundaries.parquet
    touch xenium-reseg/metrics_summary.csv
    """
}
