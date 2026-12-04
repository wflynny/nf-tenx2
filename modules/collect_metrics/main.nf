nextflow.enable.types = true

/*
 * Collect metric files from a *ranger output directory into a single JSON.
 *
 * Tool-agnostic: collect_metrics.py just traverses the directory for metric
 * file patterns, so one process serves every assay (mirrors MD5SUM). Runs in
 * parallel with the per-assay tool output hashing. id is a dataset_id or aggr_id.
 */
process COLLECT_METRICS {
    label 'process_single'

    input:
        tuple(id: String, result_dir: Path)

    output:
        tuple(id, file("collected_metrics.json"))

    script:
    """
    collect_metrics.py --tool-dir ${result_dir} --out collected_metrics.json --max-bytes ${task.ext.max_bytes}
    """

    stub:
    """
    echo '{}' > collected_metrics.json
    """
}
