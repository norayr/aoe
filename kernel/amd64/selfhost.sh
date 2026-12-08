#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-only
# Run in a target kernel/amd64 directory with a sibling ../../source tree.
set -efu

if [ "$#" -ne 2 ]; then
    echo 'usage: sh selfhost.sh /path/to/kernelcc /path/to/kernelld | --shell /path/to/kernelcli' >&2
    exit 2
fi
cc=$1
ld=$2

# Keep one build order for both bootstrap paths. The selected .Tool lines
# have literal, whitespace-separated operands (no shell substitutions).
compile() {
    if [ "$cc" = --shell ]; then
        printf 'Compiler.Compile'
        printf ' %s' "$@"
        printf '\n'
    else
        "$cc" "$@"
    fi
}

recipes() {
    for recipe in build streams linker files ld fox parser checker backend; do
        while read -r command platform operands; do
            case "$command $platform" in
                'Compiler.Compile -p=KernelAMD64'|'Compiler.Compile -p=KernelAMD64Wide')
                    compile -p=KernelAMD64Wide $operands ;;
            esac
        done < "$recipe.Tool"
    done

    while read -r command platform operands; do
        case "$command $platform" in
            'Compiler.Compile -p=KernelAMD64')
                compile -p=KernelAMD64Wide --define=UNIX,AMD64,KERNEL_WIDE_SHELL $operands ;;
        esac
    done < cli.Tool
}

if [ "$cc" = --shell ]; then
    plan=$(recipes)
    {
        printf '%s\n' "$plan"
        printf '%s\n' \
            'Linker.Link --silent --executable --fileName=kernelld KernelArguments KernelInstances Builtins KernelLD' \
            'Linker.Link --silent --executable --fileName=kernelcc KernelArguments KernelInstances Builtins KernelCC' \
            'Linker.Link --silent --executable --fileName=kernelcli KernelArguments KernelInstances KernelCLI'
    } | "$2"
else
    recipes
    "$ld" kernelld KernelArguments KernelInstances Builtins KernelLD
    ./kernelld kernelcc KernelArguments KernelInstances Builtins KernelCC
    ./kernelld kernelcli KernelArguments KernelInstances KernelCLI
fi
