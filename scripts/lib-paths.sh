# Source this in a build script, after repo is set: the compiler flags that keep this machine's folders out of what is built. The SDK's
# assertions and exceptions put __FILE__ into the binaries, which is the full path of a source file, the builder's user name with it.
#   . "$repo/scripts/lib-paths.sh"
#   strip_paths      for g++, clang and Apple's clang: the repository becomes ".", the rest of the home folder "home"
#   strip_paths_cl   the same for clang-cl (which ignores the plain flag with a warning: it has to go through /clang:)
# (of two folders that match, the later flag wins: the repository's comes last)
strip_paths=()
[[ "${HOME:-/}" == / ]] || strip_paths+=("-ffile-prefix-map=${HOME%/}=home")
strip_paths+=("-ffile-prefix-map=${repo:?set repo before lib-paths.sh}=.")
strip_paths_cl=("${strip_paths[@]/#//clang:}")
