function vy --description "Elegir un archivo en yazi y verlo con ver"
    set -l tmp (mktemp)
    yazi --chooser-file=$tmp
    if test -s $tmp
        ver (head -1 $tmp)
    end
    rm -f $tmp
end
