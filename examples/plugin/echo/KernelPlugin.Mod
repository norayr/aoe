MODULE KernelPlugin;
(* SPDX-License-Identifier: GPL-3.0-only *)
IMPORT Args := KernelArguments, Echo;

PROCEDURE Command*(CONST args: Args.List): SIGNED32;
BEGIN RETURN Echo.Run(args) END Command;

END KernelPlugin.
