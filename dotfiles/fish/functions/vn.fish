function vn --description "Elegir un archivo en yazi y abrirlo en nvim"
    set -l tmp (mktemp)
    yazi --chooser-file=$tmp
    if test -s $tmp
        nvim (head -1 $tmp)
    end
    rm -f $tmp
end
