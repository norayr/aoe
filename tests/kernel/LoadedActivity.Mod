MODULE LoadedActivity;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT Commands, KernelIO, Streams, KernelInstances, KernelArguments;

TYPE Child = OBJECT
	VAR context: Commands.Context;
	PROCEDURE &Init(context: Commands.Context);
	BEGIN SELF.context := context END Init;
	BEGIN {ACTIVE}
		VAR ch: CHAR;
		context.in.Char(ch);
		IF (context.in.res = Streams.Ok) & (KernelArguments.CurrentItem(0) = 0) THEN
			context.out.String('child read '); context.out.Char(ch); context.out.Char(0AX)
			(* Deliberately leave this buffered for the loader to flush. *)
		ELSE context.result := Commands.CommandError
		END
	END Child;

TYPE Parent = OBJECT
	VAR context: Commands.Context;
	PROCEDURE Release(context: Commands.Context);
	BEGIN {EXCLUSIVE} SELF.context := context END Release;
	BEGIN {ACTIVE, EXCLUSIVE}
		VAR child: Child;
		AWAIT(context # NIL);
		NEW(child, context)
	END Parent;

VAR parent: Parent;

PROCEDURE Run*(context: Commands.Context);
VAR ignored: SIGNED64;
BEGIN
	ignored := KernelIO.WriteLine(1,'command released worker');
	parent.Release(context)
END Run;

BEGIN NEW(parent) END LoadedActivity.
