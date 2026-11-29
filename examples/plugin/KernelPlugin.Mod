MODULE KernelPlugin;
(* SPDX-License-Identifier: GPL-3.0-only *)
IMPORT Measure;

PROCEDURE Run*(): SIGNED32;
BEGIN RETURN Measure.Value(41) END Run;

END KernelPlugin.
