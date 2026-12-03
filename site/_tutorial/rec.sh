# rec LOG 'comando shell' : registra o comando, roda com timeout e registra a saída e o exit
rec() {
  local log=$1; shift
  printf '$ %s\n' "$1" >> "$log"
  timeout 300 sh -c "$1" >> "$log" 2>&1
  local rc=$?
  printf '# exit %s\n\n' "$rc" >> "$log"
  return 0
}
