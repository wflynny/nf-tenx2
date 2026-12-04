include { XENIUMRANGER_RESEGMENT              } from "../modules/xeniumranger_resegment"
include { XENIUMRANGER_RELABEL                } from "../modules/xeniumranger_relabel"
include { MD5SUM                              } from "../modules/hash"
include { CAPTURE_WORKFLOW                    } from "../modules/metadata"
include { GENERATE_METADATA                   } from "../modules/metadata"
include { capture_workflow_json                           } from "../modules/utils"

workflow XENIUM {
    take:
        records
        pipeline_version

    main:
        wf_json = CAPTURE_WORKFLOW(capture_workflow_json(pipeline_version))

        branched = records
            .branch { rec ->
                resegment: rec.xenium?.action == 'resegment'
                relabel:   rec.xenium?.action == 'relabel'
            }

        reseg_out   = XENIUMRANGER_RESEGMENT(branched.resegment)
        relabel_out = XENIUMRANGER_RELABEL(branched.relabel)

        all_results   = reseg_out.results.mix(relabel_out.results)
        output_hashes = MD5SUM(all_results.map { rec, dir -> tuple(rec.pipeline.dataset_id as String, dir) })

        // No input checksums or metrics for xenium
        meta_ch = all_results
            .map { rec, _dir -> tuple(rec.pipeline.dataset_id as String, rec) }
            .join(output_hashes)
            .map { id, rec, out_md5 -> tuple(id, rec, out_md5, null, null) }
        meta_out = GENERATE_METADATA(meta_ch, wf_json)

    emit:
        results          = all_results
        metadata         = meta_out
        input_checksums  = channel.empty()
        fastqc           = channel.empty()
        multiqc_dataset  = channel.empty()
        multiqc_run      = channel.empty()
        aggr_results     = channel.empty()
        aggr_metrics     = channel.empty()
        aggr_checksums   = channel.empty()
}
