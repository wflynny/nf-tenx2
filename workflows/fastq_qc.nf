nextflow.enable.types = true

/*
 * FASTQ QC shared by the four NGS workflows: Falco (FastQC) per file, then a
 * MultiQC report per dataset and one for the whole run.
 *
 * take: tuple(dataset_id, fastq dir) from RESOLVE_FASTQS, where each FASTQ sits in
 *       fastq/<source dir>/.
 */

include { FASTQC          } from "../modules/fastqc"
include { MULTIQC_DATASET } from "../modules/multiqc"
include { MULTIQC         } from "../modules/multiqc"

workflow FASTQ_QC {
    take:
        fastqs: Channel<Tuple>  // (String, Path)

    main:
        fastq_ch = fastqs.flatMap { dataset_id, fq_dir ->
            files("${fq_dir}/**.fastq.gz").collect { fq ->
                tuple(dataset_id, fq.parent.name, fq)
            }
        }
        qc_dirs     = FASTQC(fastq_ch)
        ds_reports  = MULTIQC_DATASET(qc_dirs.groupBy())
        run_reports = MULTIQC(qc_dirs.map { _id, qc_dir -> qc_dir }.collect())

    emit:
        fastqc: Channel<Tuple>          = qc_dirs                                     // (String, Path)
        multiqc_dataset: Channel<Tuple> = ds_reports                                  // (String, Set<Path>)
        multiqc_run: Channel<Path>      = run_reports.flatMap { reports -> reports }
}
