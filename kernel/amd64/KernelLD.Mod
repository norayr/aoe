MODULE KernelLD;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT Args := KernelArguments, Diagnostics, IO := KernelIO, L := KernelLinker, KernelObjectPaths,
	Streams, Sys := LinuxAMD64Syscalls;

TYPE Messages = OBJECT (Diagnostics.Diagnostics)
	PROCEDURE Error*(CONST source: ARRAY OF CHAR; position: Streams.Position; CONST message: ARRAY OF CHAR);
	BEGIN IO.ErrorLine('kernelld:'); IO.ErrorLine(source); IO.ErrorLine(message) END Error;
END Messages;

PROCEDURE Main(): SIGNED32;
VAR options: L.Options; modules: Args.List; messages: Messages;
BEGIN
	L.Defaults(options); Args.Slice(2,modules);
	IF (modules.count = 0) OR ~L.ReadWord(Args.At(1),options.output) THEN
		IO.ErrorLine('usage: kernelld OUTPUT MODULE [MODULE ...]'); RETURN 2
	END;
	NEW(messages); RETURN L.Link(options,modules,messages)
END Main;

(* KernelArguments is the opening. Fall through the static initializers. *)
BEGIN KernelObjectPaths.Init; Sys.ExitThread(Main()) END KernelLD.
