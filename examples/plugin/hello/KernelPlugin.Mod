MODULE KernelPlugin;
(* SPDX-License-Identifier: GPL-3.0-only *)
IMPORT KernelIO;

PROCEDURE Run*(): SIGNED32;
BEGIN
	IF KernelIO.WriteLine(1,"Hello from a loaded module!") # 0 THEN RETURN 1 END;
	RETURN 0
END Run;

END KernelPlugin.
