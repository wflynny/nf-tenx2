nextflow.enable.types = true

/*
 * MD5 of every file under a result dir. id is a dataset_id or aggr_id.
 */
process MD5SUM {
    label 'process_single'

    input:
        tuple(id: String, result_dir: Path)

    output:
        tuple(id, file("hashes.md5"))

    script:
    """
    find -L ${result_dir} -type f -not -name '.*' | sort | while read -r f; do
        md5sum "\$f"
    done > hashes.md5
    """

    stub:
    """
    echo "d41d8cd98f00b204e9800998ecf8427e stub_file" > hashes.md5
    """
}
