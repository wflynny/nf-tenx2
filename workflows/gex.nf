nextflow.enable.types = true

/*
 * GEX workflow - handles all 10x single-cell gene expression assays.
 *
 * Supports optional aggregation: records with a matching `pipeline.aggr_id`
 * are grouped and fed to cellranger aggr after individual count/multi completes.
 */

include { CELLRANGER_MULTI                        } from "../modules/cellranger_multi"
include { CELLRANGER_COUNT                        } from "../modules/cellranger_count"
include { CELLRANGER_AGGR                         } from "../modules/cellranger_aggr"
include { RESOLVE_FASTQS                          } from "../modules/resolve_fastqs"
include { PUBLISH_FASTQS                          } from "../modules/publish_fastqs"
include { FASTQ_QC                                } from "./fastq_qc"
include { MD5SUM                                  } from "../modules/hash"
include { MD5SUM as MD5SUM_INPUTS                 } from "../modules/hash"
include { MD5SUM as MD5SUM_AGGR                   } from "../modules/hash"
include { COLLECT_METRICS                         } from "../modules/collect_metrics"
include { COLLECT_METRICS as COLLECT_METRICS_AGGR } from "../modules/collect_metrics"
include { CAPTURE_WORKFLOW                        } from "../modules/metadata"
include { GENERATE_METADATA                       } from "../modules/metadata"
include { RECORD_TO_JSON_FILE                     } from "../modules/file_parsing"
include { RECORD_TO_JSON_FILE as RECORD_TO_JSON_FILE_MULTI } from "../modules/file_parsing"
include { JSON_TO_MULTI_CSV                       } from "../modules/file_parsing"
include { JSON_TO_LIBRARIES_CSV                   } from "../modules/file_parsing"
include { recordFromMap                           } from "../modules/types"
include { capture_workflow_json                   } from "../modules/utils"


workflow GEX {
    take:
        records: Channel<Map>
        pipeline_version: String
        pubdir: String

    main:
        // Records were checked by VALIDATE_RECORDS in main.nf. Lift each into a
        // typed TenxNGSRecord; it is lowered back to record.raw at serialization
        // and emit boundaries.
        validated = records.map { raw -> recordFromMap(raw) }

        // -- Workflow provenance (once per run)
        wf_json = CAPTURE_WORKFLOW(channel.value(capture_workflow_json(pipeline_version)))

        // -- Resolve FASTQs on compute node
        resolved = RESOLVE_FASTQS(validated.map { rec -> tuple(rec.pipeline.dataset_id, rec.libraries) })

        // -- Publish FASTQs to client-accessible dir on a compute node
        //    (decoupled from analysis; nothing downstream depends on it).
        PUBLISH_FASTQS(resolved, pubdir)

        // -- FASTQ QC: Falco per file, MultiQC per dataset and per run --
        qc = FASTQ_QC(resolved)

        // -- Hash inputs (parallel with tools)
        input_hashes = MD5SUM_INPUTS(resolved)

        // -- A samples block routes a record to cellranger multi
        count_json = RECORD_TO_JSON_FILE(validated.filter { rec -> rec.samples == null })
        count_csv  = JSON_TO_LIBRARIES_CSV(count_json)
        count_out  = CELLRANGER_COUNT(count_csv)

        // -- cellranger multi
        multi_json = RECORD_TO_JSON_FILE_MULTI(validated.filter { rec -> rec.samples != null })
        multi_csv  = JSON_TO_MULTI_CSV(multi_json)
        multi_out  = CELLRANGER_MULTI(multi_csv)

        // -- Hashes, metrics and metadata for both
        all_results   = count_out.mix(multi_out)
        tool_dirs     = all_results.map { rec, dir -> tuple(rec.pipeline.dataset_id, dir) }
        output_hashes = MD5SUM(tool_dirs)
        tool_metrics  = COLLECT_METRICS(tool_dirs)

        // Typed join works on records, so name each part before joining on id.
        meta_ch = all_results
            .map { rec, _dir -> record(id: rec.pipeline.dataset_id, raw: rec.raw) }
            .join(output_hashes.map { id, md5 -> record(id: id, out_md5: md5) }, by: 'id')
            .join(input_hashes.map { id, md5 -> record(id: id, in_md5: md5) }, by: 'id')
            .join(tool_metrics.map { id, json -> record(id: id, metrics: json) }, by: 'id')
            .map { r -> tuple(r.id, r.raw, r.out_md5, r.in_md5, r.metrics) }
        meta_out = GENERATE_METADATA(meta_ch, wf_json)

        // -- cellranger aggr (optional). Rows are sorted by dataset_id so the
        //    aggr CSV, and the task hash, are the same on every run.
        aggr_ch = all_results
            .filter { rec, _dir -> rec.pipeline.aggr_id != null }
            .map { rec, dir ->
                tuple(tuple(rec.pipeline.aggr_id, rec.pipeline.tool_version),
                      tuple(rec.pipeline.dataset_id, file("${dir}/molecule_info.h5")))
            }
            .groupBy()
            .map { key, rows ->
                def sorted = rows.toSorted { r -> r[0] }
                tuple(key[0], key[1], sorted.collect { r -> r[0] }.toList(), sorted.collect { r -> r[1] }.toList())
            }

        aggr_out         = CELLRANGER_AGGR(aggr_ch)
        aggr_hashes      = MD5SUM_AGGR(aggr_out)
        aggr_metrics_out = COLLECT_METRICS_AGGR(aggr_out)

    emit:
        // Lower the typed record back to its raw map at the workflow boundary so
        // downstream publishing (incl. the datasets.json index) is unchanged.
        results: Channel<Tuple>         = all_results.map { rec, dir -> tuple(rec.raw, dir) }  // (Map, Path)
        metadata: Channel<Tuple>        = meta_out                                             // (String, Path)
        input_checksums: Channel<Tuple> = input_hashes                                         // (String, Path)
        fastqc: Channel<Tuple>          = qc.fastqc                                            // (String, Path)
        multiqc_dataset: Channel<Tuple> = qc.multiqc_dataset                                   // (String, Set<Path>)
        multiqc_run: Channel<Path>      = qc.multiqc_run
        aggr_results: Channel<Tuple>    = aggr_out                                             // (String, Path)
        aggr_metrics: Channel<Tuple>    = aggr_metrics_out                                     // (String, Path)
        aggr_checksums: Channel<Tuple>  = aggr_hashes                                          // (String, Path)
}
