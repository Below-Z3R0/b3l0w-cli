# Print an optspec for argparse to handle cmd's options that are independent of any subcommand.
function __fish_termpdf_global_optspecs
    string join \n w/watch pdfium-lib= dark force-kitty text-only h/help
end

function __fish_termpdf_needs_command
    # Figure out if the current invocation already has a command.
    set -l cmd (commandline -opc)
    set -e cmd[1]
    argparse -s (__fish_termpdf_global_optspecs) -- $cmd 2>/dev/null
    or return
    if set -q argv[1]
        # Also print the command, so this can be used to figure out what it is.
        echo $argv[1]
        return 1
    end
    return 0
end

function __fish_termpdf_using_subcommand
    set -l cmd (__fish_termpdf_needs_command)
    test -z "$cmd"
    and return 1
    contains -- $cmd[1] $argv
end

complete -c termpdf -n "__fish_termpdf_needs_command" -l pdfium-lib -d 'Path to a PDFium dynamic library or directory' -r -F
complete -c termpdf -n "__fish_termpdf_needs_command" -s w -l watch -d 'Reload the PDF when the file changes'
complete -c termpdf -n "__fish_termpdf_needs_command" -l dark -d 'Start the terminal viewer in dark mode'
complete -c termpdf -n "__fish_termpdf_needs_command" -l force-kitty -d 'Render PDF pages as images even when terminal detection does not recognize this terminal'
complete -c termpdf -n "__fish_termpdf_needs_command" -l text-only -d 'Skip image rendering and use text-only output even when the terminal supports graphics'
complete -c termpdf -n "__fish_termpdf_needs_command" -s h -l help -d 'Print help (see more with \'--help\')'
complete -c termpdf -n "__fish_termpdf_needs_command" -a "extract" -d 'Extract a stable layout pack for agents and LLMs'
complete -c termpdf -n "__fish_termpdf_needs_command" -a "grep" -d 'Search text lines in a layout pack and return stable refs'
complete -c termpdf -n "__fish_termpdf_needs_command" -a "completions" -d 'Generate a shell completion script on stdout'
complete -c termpdf -n "__fish_termpdf_needs_command" -a "help" -d 'Print this message or the help of the given subcommand(s)'
complete -c termpdf -n "__fish_termpdf_using_subcommand extract" -l out -d 'Output layout pack directory' -r -f -a "(__fish_complete_directories)"
complete -c termpdf -n "__fish_termpdf_using_subcommand extract" -l pdfium-lib -d 'Path to a PDFium dynamic library or directory' -r -F
complete -c termpdf -n "__fish_termpdf_using_subcommand extract" -l overwrite -d 'Replace an existing TermPDF layout pack'
complete -c termpdf -n "__fish_termpdf_using_subcommand extract" -s h -l help -d 'Print help (see more with \'--help\')'
complete -c termpdf -n "__fish_termpdf_using_subcommand grep" -s i -l ignore-case -d 'Search case-insensitively'
complete -c termpdf -n "__fish_termpdf_using_subcommand grep" -l literal -d 'Interpret PATTERN as literal text instead of a regular expression'
complete -c termpdf -n "__fish_termpdf_using_subcommand grep" -l json -d 'Print structured JSON results'
complete -c termpdf -n "__fish_termpdf_using_subcommand grep" -l refs-only -d 'Print only matching refs'
complete -c termpdf -n "__fish_termpdf_using_subcommand grep" -s h -l help -d 'Print help (see more with \'--help\')'
complete -c termpdf -n "__fish_termpdf_using_subcommand completions" -s h -l help -d 'Print help (see more with \'--help\')'
complete -c termpdf -n "__fish_termpdf_using_subcommand help; and not __fish_seen_subcommand_from extract grep completions help" -f -a "extract" -d 'Extract a stable layout pack for agents and LLMs'
complete -c termpdf -n "__fish_termpdf_using_subcommand help; and not __fish_seen_subcommand_from extract grep completions help" -f -a "grep" -d 'Search text lines in a layout pack and return stable refs'
complete -c termpdf -n "__fish_termpdf_using_subcommand help; and not __fish_seen_subcommand_from extract grep completions help" -f -a "completions" -d 'Generate a shell completion script on stdout'
complete -c termpdf -n "__fish_termpdf_using_subcommand help; and not __fish_seen_subcommand_from extract grep completions help" -f -a "help" -d 'Print this message or the help of the given subcommand(s)'
