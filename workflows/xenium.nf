nextflow.enable.types = true

include { XENIUMRANGER_RESEGMENT              } from "../modules/xeniumranger_resegment"
include { XENIUMRANGER_RELABEL                } from "../modules/xeniumranger_relabel"
include { MD5SUM                              } from "../modules/hash"
include { CAPTURE_WORKFLOW                    } from "../modules/metadata"
include { GENERATE_METADATA                   } from "../modules/metadata"
include { capture_workflow_json                           } from "../modules/utils"

workflow XENIUM {
    take:
        records: Channel<Map>
        pipeline_version: String

    main:
        wf_json = CAPTURE_WORKFLOW(channel.value(capture_workflow_json(pipeline_version)))

        reseg_out   = XENIUMRANGER_RESEGMENT(records.filter { rec -> rec.xenium?.action == 'resegment' })
        relabel_out = XENIUMRANGER_RELABEL(records.filter { rec -> rec.xenium?.action == 'relabel' })

        all_results   = reseg_out.mix(relabel_out)
        output_hashes = MD5SUM(all_results.map { rec, dir -> tuple(rec.pipeline.dataset_id as String, dir) })

        // No input checksums or metrics for xenium. Typed join works on records.
        meta_ch = all_results
            .map { rec, _dir -> record(id: rec.pipeline.dataset_id as String, raw: rec) }
            .join(output_hashes.map { id, md5 -> record(id: id, out_md5: md5) }, by: 'id')
            .map { r -> tuple(r.id, r.raw, r.out_md5, null, null) }
        meta_out = GENERATE_METADATA(meta_ch, wf_json)

    emit:
        results: Channel<Tuple>         = all_results      // (Map, Path)
        metadata: Channel<Tuple>        = meta_out         // (String, Path)
        input_checksums: Channel<Tuple> = channel.empty()  // (String, Path)
        fastqc: Channel<Tuple>          = channel.empty()  // (String, Path)
        multiqc_dataset: Channel<Tuple> = channel.empty()  // (String, Set<Path>)
        multiqc_run: Channel<Path>      = channel.empty()
        aggr_results: Channel<Tuple>    = channel.empty()  // (String, Path)
        aggr_metrics: Channel<Tuple>    = channel.empty()  // (String, Path)
        aggr_checksums: Channel<Tuple>  = channel.empty()  // (String, Path)
}
