#!/bin/sh
# Stand-in for poppler's pdftoppm in tests: called as
#   fake-pdftoppm.sh -png -scale-to-x W -scale-to-y -1 -f 1 -l N <file.pdf> <out-prefix>
# and writes three small page images <out-prefix>-1.png .. -3.png, like pdftoppm does.
for last; do :; done
prefix="$last"
page='iVBORw0KGgoAAAANSUhEUgAAAFUAAABuCAIAAADZKshjAAAAoElEQVR42u3dwQkAIAwEwZRtiXaVIBYhcnMdDPGxP2tnr/jPOm/8/Pz8/Pz8/Pz8/Pz8/Pz8/Hfr87k/Pz8/Pz8/P7/+c39+fn5+fn5+fv3n/vz8/Pz8/Pz8+s/9+fn5+fn5+fWf/vP++fn5+fn5+fWf/vP++fn5+fn5+fWf/vP++fn5+fn5+fn5+fn5+fn5+fn5+fn5+fn5+Z/5/f8VugFXnnlb/91DdgAAAABJRU5ErkJggg=='
for n in 1 2 3; do
    printf '%s' "$page" | base64 -d > "$prefix-$n.png" || exit 1
done
exit 0
