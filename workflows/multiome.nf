nextflow.enable.types = true

include { CELLRANGER_ARC_COUNT                } from "../modules/cellranger-arc_count"
include { CELLRANGER_ARC_AGGR                 } from "../modules/cellranger-arc_aggr"
include { RESOLVE_FASTQS                      } from "../modules/resolve_fastqs"
include { PUBLISH_FASTQS                      } from "../modules/publish_fastqs"
include { FASTQ_QC                            } from "./fastq_qc"
include { MD5SUM                              } from "../modules/hash"
include { MD5SUM as MD5SUM_INPUTS             } from "../modules/hash"
include { MD5SUM as MD5SUM_AGGR               } from "../modules/hash"
include { COLLECT_METRICS                     } from "../modules/collect_metrics"
include { COLLECT_METRICS as COLLECT_METRICS_AGGR } from "../modules/collect_metrics"
include { CAPTURE_WORKFLOW                    } from "../modules/metadata"
include { GENERATE_METADATA                   } from "../modules/metadata"
include { RECORD_TO_JSON_FILE                 } from "../modules/file_parsing"
include { JSON_TO_LIBRARIES_CSV               } from "../modules/file_parsing"
include { recordFromMap                       } from "../modules/types"
include { capture_workflow_json               } from "../modules/utils"

workflow MULTIOME {
    take:
        records: Channel<Map>
        pipeline_version: String
        pubdir: String

    main:
        // Records were checked by VALIDATE_RECORDS in main.nf. Lift each into a
        // typed TenxNGSRecord; it is lowered back to record.raw at serialization
        // and emit boundaries.
        validated = records.map { raw -> recordFromMap(raw) }

        wf_json = CAPTURE_WORKFLOW(channel.value(capture_workflow_json(pipeline_version)))

        // -- Resolve FASTQs on compute node
        resolved = RESOLVE_FASTQS(validated.map { rec -> tuple(rec.pipeline.dataset_id, rec.libraries) })

        // -- Publish FASTQs to client-accessible dir on a compute node
        //    (decoupled from analysis; nothing downstream depends on it).
        PUBLISH_FASTQS(resolved, pubdir)

        // -- FASTQ QC: Falco per file, MultiQC per dataset and per run --
        qc = FASTQ_QC(resolved)

        // -- Hash inputs (parallel with tool)
        input_hashes = MD5SUM_INPUTS(resolved)

        // -- Tool execution
        tool_json = RECORD_TO_JSON_FILE(validated)
        tool_csv  = JSON_TO_LIBRARIES_CSV(tool_json)
        tool_out  = CELLRANGER_ARC_COUNT(tool_csv)
        tool_dirs     = tool_out.map { rec, dir -> tuple(rec.pipeline.dataset_id, dir) }
        output_hashes = MD5SUM(tool_dirs)
        tool_metrics  = COLLECT_METRICS(tool_dirs)

        // Typed join works on records, so name each part before joining on id.
        meta_ch = tool_out
            .map { rec, _dir -> record(id: rec.pipeline.dataset_id, raw: rec.raw) }
            .join(output_hashes.map { id, md5 -> record(id: id, out_md5: md5) }, by: 'id')
            .join(input_hashes.map { id, md5 -> record(id: id, in_md5: md5) }, by: 'id')
            .join(tool_metrics.map { id, json -> record(id: id, metrics: json) }, by: 'id')
            .map { r -> tuple(r.id, r.raw, r.out_md5, r.in_md5, r.metrics) }
        meta_out = GENERATE_METADATA(meta_ch, wf_json)

        // -- cellranger-arc aggr (optional). Rows are sorted by dataset_id so the
        //    aggr CSV, and the task hash, are the same on every run.
        aggr_ch = tool_out
            .filter { rec, _dir -> rec.pipeline.aggr_id != null }
            .map { rec, dir ->
                tuple(tuple(rec.pipeline.aggr_id, rec.pipeline.tool_version, rec.multiome.reference as String),
                      tuple(rec.pipeline.dataset_id,
                            file("${dir}/atac_fragments.tsv.gz"),
                            file("${dir}/per_barcode_metrics.csv"),
                            file("${dir}/gex_molecule_info.h5")))
            }
            .groupBy()
            .map { key, rows ->
                def sorted = rows.toSorted { r -> r[0] }
                tuple(key[0], key[1], key[2], sorted.collect { r -> r[0] }.toList(),
                      sorted.collect { r -> r[1] }.toList(), sorted.collect { r -> r[2] }.toList(),
                      sorted.collect { r -> r[3] }.toList())
            }

        aggr_out         = CELLRANGER_ARC_AGGR(aggr_ch)
        aggr_hashes      = MD5SUM_AGGR(aggr_out)
        aggr_metrics_out = COLLECT_METRICS_AGGR(aggr_out)

    emit:
        // Lower the typed record back to its raw map at the workflow boundary so
        // downstream publishing (incl. the datasets.json index) is unchanged.
        results: Channel<Tuple>         = tool_out.map { rec, dir -> tuple(rec.raw, dir) }  // (Map, Path)
        metadata: Channel<Tuple>        = meta_out                                          // (String, Path)
        input_checksums: Channel<Tuple> = input_hashes                                      // (String, Path)
        fastqc: Channel<Tuple>          = qc.fastqc                                         // (String, Path)
        multiqc_dataset: Channel<Tuple> = qc.multiqc_dataset                                // (String, Set<Path>)
        multiqc_run: Channel<Path>      = qc.multiqc_run
        aggr_results: Channel<Tuple>    = aggr_out                                          // (String, Path)
        aggr_metrics: Channel<Tuple>    = aggr_metrics_out                                  // (String, Path)
        aggr_checksums: Channel<Tuple>  = aggr_hashes                                       // (String, Path)
}
