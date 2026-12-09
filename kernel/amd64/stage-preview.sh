#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-only
# Stage trusted, already-built Linux amd64 tools; do not replace an installation.
set -eu

fail() { printf 'stage-preview: %s\n' "$*" >&2; exit 1; }
if [ "$#" -ne 3 ]; then
    echo 'usage: sh stage-preview.sh WIDE_KERNEL_AMD64 HOSTED_DISTRIBUTION NEW_DIRECTORY' >&2
    exit 2
fi

wide=$(CDPATH= cd -- "$1" && pwd -P)
hosted=$(CDPATH= cd -- "$2" && pwd -P)
destination=$3
[ ! -e "$destination" ] && [ ! -L "$destination" ] || fail 'destination already exists'

for tool in kernelcli kernelcc kernelld; do
    [ -f "$wide/$tool" ] && [ -x "$wide/$tool" ] || fail "missing native $tool"
    elf=$(LC_ALL=C readelf -h -lW "$wide/$tool") || fail "cannot read native $tool ELF"
    printf '%s\n' "$elf" | grep -Eq 'Class:[[:space:]]+ELF64$' || fail "$tool is not ELF64"
    printf '%s\n' "$elf" | grep -Eq 'Machine:.*X86-64$' || fail "$tool is not amd64"
    if printf '%s\n' "$elf" | grep -Eq '^[[:space:]]+(INTERP|DYNAMIC)[[:space:]]'; then
        fail "$tool requires dynamic loading"
    fi
done
[ -f "$hosted/bin/amd64/aoe" ] && [ -x "$hosted/bin/amd64/aoe" ] || fail 'missing hosted aoe'
elf=$(LC_ALL=C readelf -lW "$hosted/bin/amd64/aoe") || fail 'cannot read hosted aoe ELF'
printf '%s\n' "$elf" | grep -Eq '^[[:space:]]+INTERP[[:space:]]' || fail 'hosted aoe has no ELF interpreter'

for module in Compiler KernelCLI KernelArguments KernelInstances Builtins grep regex; do
    [ -f "$wide/obj/amd64/$module.Obj" ] || fail "missing wide $module.Obj"
done
for module in Compiler Commands Files FoxAMDBackend; do
    [ -f "$hosted/obj/amd64/$module.Obj" ] && [ -f "$hosted/obj/amd64/$module.Sym" ] || fail "missing hosted $module artifacts"
done

# Refuse e.g. a tree made by converting just the last recipe to the wide
# profile. Inspection streams object metadata; it never loads module code.
for file in "$wide"/obj/amd64/*.Obj; do
    name=${file##*/}
    [ -f "${file%.Obj}.Sym" ] || fail "missing symbol file for $name"
    sections=$(cd "$wide" && ./kernelcli KernelObjects.Inspect --sections < "$file") || fail "cannot inspect $name"
    printf '%s\n' "$sections" | awk -v marker="${name%.Obj}.@KernelABI.linux-amd64-v2" '
        $1 == "section" && index($3, ".@KernelABI.") { if ($3 != marker) exit 1; count++ }
        END { if (count != 1) exit 1 }
    ' || fail "$name does not declare the wide kernel ABI"
done

# The hosted reader finds obj/amd64 via /proc/self/exe. Put its real ELF
# beside its own object tree and expose aoec with relative symlinks.
mkdir -- "$destination"
mkdir -p -- "$destination/bin/amd64" "$destination/obj/amd64" \
    "$destination/hosted/bin/amd64" "$destination/hosted/obj/amd64"
cp -p -- "$wide/kernelcli" "$destination/bin/amd64/aoe"
cp -p -- "$wide/kernelcc" "$wide/kernelld" "$destination/bin/amd64/"
cp -p -- "$hosted/bin/amd64/aoe" "$destination/hosted/bin/amd64/aoec"
cp -p -- "$wide"/obj/amd64/*.Obj "$wide"/obj/amd64/*.Sym "$destination/obj/amd64/"
cp -p -- "$hosted"/obj/amd64/*.Obj "$hosted"/obj/amd64/*.Sym "$destination/hosted/obj/amd64/"
for notice in license.txt license-polpo.txt UPSTREAM.md; do
    if [ -f "$hosted/$notice" ]; then cp -p -- "$hosted/$notice" "$destination/"; fi
done
ln -s -- ../../hosted/bin/amd64/aoec "$destination/bin/amd64/aoec"
ln -s -- bin/amd64/aoe "$destination/aoe"
ln -s -- bin/amd64/aoec "$destination/aoec"
