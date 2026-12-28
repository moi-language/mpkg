# shellcheck shell=bash
_mpkg_native() {
    local word=${COMP_WORDS[COMP_CWORD]} library
    COMPREPLY=()
    case $COMP_CWORD in
        1) COMPREPLY=( $(compgen -W 'add install build check run test fetch new init metadata search update login logout whoami publish withdraw' -- "$word") ) ;;
        2) [[ ${COMP_WORDS[1]} == add ]] && COMPREPLY=( $(compgen -W '--native' -- "$word") ) ;;
        3) [[ ${COMP_WORDS[1]} == add && ${COMP_WORDS[2]} == --native ]] &&
            COMPREPLY=( $(compgen -W 'c cpp rust' -- "$word") ) ;;
        4) if [[ ${COMP_WORDS[1]} == add && ${COMP_WORDS[2]} == --native ]]; then
               case ${COMP_WORDS[3]} in
                   c|cpp|rust)
                       while IFS= read -r library; do
                           COMPREPLY+=("$library")
                       done < <(command mpkg complete --native "${COMP_WORDS[3]}" "$word" 2>/dev/null)
                       ;;
               esac
           fi ;;
    esac
    return 0
}
complete -F _mpkg_native mpkg
