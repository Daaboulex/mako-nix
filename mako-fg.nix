{
  fetchgit,
  jq,
  runCommand,
}:
let
  version = "1.34";
  release = fetchgit {
    url = "https://huggingface.co/eugeniosegala/MAKO-FG";
    tag = "V${version}";
    fetchLFS = true;
    sparseCheckout = [
      "model"
      "runtime/x64/bin"
    ];
    hash = "sha256-nkIRUp3VMqw/VqRR4nRrlaZUURIJvqpedSKQ3mrHI/0=";
  };
in
runCommand "mako-fg-releases-${version}"
  {
    nativeBuildInputs = [ jq ];
    passthru = { inherit release version; };
  }
  ''
    folder=$(jq -er '.folder' ${release}/version.json)
    mkdir "$out"
    ln -s ${release} "$out/$folder"
    jq '{active: .version, versions: [{version, folder}]}' ${release}/version.json > "$out/versions.json"
  ''
