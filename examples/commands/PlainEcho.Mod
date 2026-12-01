MODULE PlainEcho;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT Args := KernelArguments, Echo, KernelIO;

PROCEDURE Run*;
VAR index, ignored: SIGNED64; text: ADDRESS;
BEGIN
	index := 0;
	LOOP
		text := Args.CurrentItem(index); IF text = 0 THEN RETURN END;
		IF ~Echo.Word(text) THEN ignored := KernelIO.WriteLine(2,"PlainEcho: write failed"); RETURN END;
		INC(index)
	END
END Run;

END PlainEcho.
