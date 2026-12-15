function ver --description "Ver md, pdf, docx, epub e imágenes en la terminal"
    set -l page 1
    set -l page_given 0
    set -l text_only 0
    set -l file

    for a in $argv
        switch $a
            case -t --text
                set text_only 1
            case '-p*'
                set page (string replace -r '^-p' '' -- $a)
                set page_given 1
            case '-*'
                echo "ver: opción desconocida: $a" >&2
                echo "uso: ver [-t] [-p N] archivo" >&2
                return 1
            case '*'
                set file $a
        end
    end

    if test -z "$file"
        echo "uso: ver [-t] [-p N] archivo" >&2
        return 1
    end
    if not test -f "$file"
        echo "ver: no existe: $file" >&2
        return 1
    end

    set -l ext (string lower (path extension -- $file))

    switch $ext
        case .md .markdown
            glow -p "$file"

        case .pdf
            if test $text_only -eq 1
                pdftotext -layout "$file" - | less -R
            else if test $page_given -eq 0
                if command -q termpdf
                    termpdf "$file"
                else
                    __ver_pdf_page "$file" 1
                end
            else
                __ver_pdf_page "$file" $page
            end

        case .docx .doc .odt .rtf
            if test $text_only -eq 1
                pandoc "$file" -t gfm 2>/dev/null | glow -
            else
                # Word con su formato real: LibreOffice lo pasa a PDF y se
                # muestra la página renderizada. pandoc pierde tablas,
                # imágenes y estilos, así que queda de fallback.
                set -l tmp (mktemp -d)
                set -l base (path basename -- $file | string replace -r '\.[^.]+$' '')
                libreoffice --headless --convert-to pdf --outdir $tmp "$file" >/dev/null 2>&1
                if test -f "$tmp/$base.pdf"
                    if command -q termpdf
                        termpdf "$tmp/$base.pdf"
                    else
                        __ver_pdf_page "$tmp/$base.pdf" $page
                    end
                    rm -rf $tmp
                else
                    rm -rf $tmp
                    pandoc "$file" -t gfm 2>/dev/null | glow -
                end
            end

        case .epub
            pandoc "$file" -t gfm 2>/dev/null | glow -

        case .png .jpg .jpeg .gif .webp .bmp
            chafa --format=kitty "$file"

        case '*'
            bat --style=plain "$file"
    end
end

function __ver_pdf_page --description "Renderiza una página de PDF como imagen"
    set -l pdf $argv[1]
    set -l page $argv[2]
    set -l tmp (mktemp -d)
    pdftoppm -png -r 150 -f $page -l $page -singlefile "$pdf" "$tmp/page" >/dev/null 2>&1
    if test -f "$tmp/page.png"
        chafa --format=kitty "$tmp/page.png"
        echo (set_color brblack)"página $page — usá: ver -p N"(set_color normal)
        rm -rf $tmp
    else
        echo "ver: no pude renderizar la página $page" >&2
        rm -rf $tmp
        return 1
    end
end
