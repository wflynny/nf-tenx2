#!/usr/bin/env nextflow

nextflow.enable.moduleBinaries = true
nextflow.enable.types = true

include { GEX        } from "./workflows/gex"
include { ATAC       } from "./workflows/atac"
include { MULTIOME   } from "./workflows/multiome"
include { VISIUM     } from "./workflows/visium"
include { XENIUM     } from "./workflows/xenium"
include { VALIDATE_RECORDS } from "./modules/validate_records"

params {
    // Folder of input JSONs, one per dataset. Only <folder>/*.json is read, not subfolders.
    inputDir: Path
    // gex | atac | multiome | visium | xenium
    pipeline: String
}

workflow {
    main:
        // All params access is confined to this entry workflow
        def version  = workflow.manifest.version
        def pipeline = params.pipeline
        def pubdir   = "${workflow.outputDir}"

        log.info """
        ==========================================
          nf-tenx2 v${version}
          10x Genomics Processing Pipeline
        ==========================================
        Pipeline  : ${pipeline}
        Input dir : ${params.inputDir}
        Output dir: ${pubdir}
        Profile   : ${workflow.profile}
        ------------------------------------------
        """.stripIndent()

        def json_files = files("${params.inputDir}/*.json").toList()
        if (json_files.size() == 0) {
            error "No *.json files directly inside --input-dir ${params.inputDir}"
        }
        // Records are parsed only after every JSON passes the check (bad JSON
        // included). JsonSlurperClassic gives plain HashMaps; JsonSlurper's
        // LazyMap throws NPEs under concurrent channel access.
        records = VALIDATE_RECORDS(pipeline, json_files).flatMap { _ok ->
            json_files.collect { f -> new groovy.json.JsonSlurperClassic().parseText(f.text) as Map }
        }

        // Each per-assay workflow returns a uniform set of named channels.
        // Pipelines that don't produce a given output emit channel.empty().
        def out
        if (pipeline == 'gex') {
            out = GEX(records, version, pubdir)
        } else if (pipeline == 'atac') {
            out = ATAC(records, version, pubdir)
        } else if (pipeline == 'multiome') {
            out = MULTIOME(records, version, pubdir)
        } else if (pipeline == 'visium') {
            out = VISIUM(records, version, pubdir)
        } else if (pipeline == 'xenium') {
            out = XENIUM(records, version)
        } else {
            error "Unknown pipeline '${pipeline}'. Use one of: gex, atac, multiome, visium, xenium"
        }

    publish:
        results          = out.results
        metadata         = out.metadata
        input_checksums  = out.input_checksums
        fastqc           = out.fastqc
        multiqc_dataset  = out.multiqc_dataset
        multiqc_run      = out.multiqc_run
        aggr_results     = out.aggr_results
        aggr_metrics     = out.aggr_metrics
        aggr_checksums   = out.aggr_checksums

    onComplete:
        log.info "Pipeline complete. Status: ${workflow.success ? 'OK' : 'FAILED'}"
}

output {
    // Per-dataset analysis tree (cellranger / spaceranger / xeniumranger)
    results {
        path { rec, _dir -> rec.pipeline.dataset_id }
        index {
            path 'datasets.json'
        }
    }
    // Per-dataset pipeline metadata JSON
    metadata {
        path { dataset_id, _meta -> dataset_id }
    }
    // Per-dataset FASTQ input checksums. Entries are fastq/..., so the file
    // sits at the dataset root (md5sum -c from <dataset_id>/).
    input_checksums {
        path { dataset_id, _md5 -> dataset_id }
    }
    // Per-dataset FastQC results (one <run>_<file>_fastqc dir per FASTQ)
    fastqc {
        path { dataset_id, _qc_dir -> "${dataset_id}/fastq/qc" }
    }
    // Per-dataset MultiQC report
    multiqc_dataset {
        path { dataset_id, _files -> "${dataset_id}/fastq/qc" }
    }
    // Run-level MultiQC report
    multiqc_run {
        path 'multiqc'
    }
    // Aggregated cellranger/spaceranger results, keyed by aggr_id
    aggr_results {
        path { aggr_id, _dir -> aggr_id }
    }
    // Collected metrics per aggregation, keyed by aggr_id
    aggr_metrics {
        path { aggr_id, _json -> aggr_id }
    }
    // MD5 checksums of the aggregated output tree, keyed by aggr_id
    aggr_checksums {
        path { aggr_id, _md5 -> aggr_id }
    }
}
