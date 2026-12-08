#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-only
# Run in a target kernel/amd64 directory with a sibling ../../source tree.
set -efu

if [ "$#" -ne 2 ]; then
    echo 'usage: sh selfhost.sh /path/to/kernelcc /path/to/kernelld' >&2
    exit 2
fi
cc=$1
ld=$2

# The .Tool recipes contain literal, whitespace-separated operands. Reuse
# only the kernel compile lines; the hosted linker and runner are not used.
for recipe in build streams linker files ld fox parser checker backend; do
    while read -r command platform operands; do
        case "$command $platform" in
            'Compiler.Compile -p=KernelAMD64'|'Compiler.Compile -p=KernelAMD64Wide')
                "$cc" -p=KernelAMD64Wide $operands ;;
        esac
    done < "$recipe.Tool"
done

while read -r command platform operands; do
    case "$command $platform" in
        'Compiler.Compile -p=KernelAMD64')
            "$cc" -p=KernelAMD64Wide --define=UNIX,AMD64,KERNEL_WIDE_SHELL $operands ;;
    esac
done < cli.Tool

"$ld" kernelld KernelArguments KernelInstances Builtins KernelLD
./kernelld kernelcc KernelArguments KernelInstances Builtins KernelCC
./kernelld kernelcli KernelArguments KernelInstances KernelCLI
