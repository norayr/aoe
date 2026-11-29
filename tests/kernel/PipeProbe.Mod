MODULE PipeProbe;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT P := KernelPipes, KernelInstances, Sys := LinuxAMD64Syscalls;

CONST Total = P.DefaultCapacity * 13 + 71;

TYPE Producer = OBJECT
	VAR pipe: P.Pipe; result-: SIGNED64;
	PROCEDURE &Init(p: P.Pipe);
	BEGIN pipe := p END Init;
	PROCEDURE Run;
	VAR buf: ARRAY 701 OF CHAR; sent, size, i, pos, n: SIGNED64;
	BEGIN
		sent := 0;
		WHILE sent < Total DO
			size := LEN(buf); IF size > Total-sent THEN size := Total-sent END;
			FOR i := 0 TO size-1 DO buf[i] := CHR((sent+i) MOD 251) END;
			pos := 0;
			WHILE pos < size DO
				n := pipe.Write(buf, pos, size-pos);
				IF n <= 0 THEN result := n; RETURN END;
				INC(pos, n)
			END;
			INC(sent, size)
		END;
		result := sent
	END Run;
	BEGIN {ACTIVE} Run; pipe.CloseWrite END Producer;

	Consumer = OBJECT
	VAR pipe: P.Pipe; result-: SIGNED64;
	PROCEDURE &Init(p: P.Pipe);
	BEGIN pipe := p END Init;
	PROCEDURE Verify(): SIGNED64;
	VAR buf: ARRAY 257 OF CHAR; n, i, got: SIGNED64;
	BEGIN
		got := 0;
		LOOP
			n := pipe.Read(buf, 1, LEN(buf)-1);
			IF n < 0 THEN RETURN n END;
			IF n = 0 THEN RETURN got END;
			FOR i := 0 TO n-1 DO IF buf[1+i] # CHR((got+i) MOD 251) THEN RETURN -1 END END;
			INC(got, n)
		END
	END Verify;
	BEGIN {ACTIVE} result := Verify(); pipe.CloseRead END Consumer;

PROCEDURE CheckCapacity(pipe: P.Pipe; size: SIGNED32): BOOLEAN;
VAR buf: ARRAY 8200 OF CHAR;
BEGIN
	IF pipe = NIL THEN RETURN FALSE END;
	IF pipe.Write(buf, 0, LEN(buf)) # size THEN RETURN FALSE END;
	pipe.CloseWrite;
	IF pipe.Read(buf, 0, LEN(buf)) # size THEN RETURN FALSE END;
	IF pipe.Read(buf, 0, 1) # 0 THEN RETURN FALSE END;
	pipe.CloseRead; RETURN TRUE
END CheckCapacity;

PROCEDURE Check(): SIGNED64;
VAR pipe: P.Pipe; producer: Producer; consumer: Consumer; buf: ARRAY 1 OF CHAR;
BEGIN
	IF (P.NewSized(0) # NIL) OR (P.NewSized(-1) # NIL) THEN RETURN 6 END;
	NEW(pipe); IF ~CheckCapacity(pipe, P.DefaultCapacity) THEN RETURN 7 END;
	IF ~CheckCapacity(P.NewSized(1), 1) OR ~CheckCapacity(P.NewSized(8193), 8193) THEN RETURN 8 END;
	pipe := P.NewSized(1009); IF pipe = NIL THEN RETURN 9 END;
	NEW(consumer, pipe); NEW(producer, pipe);
	IF (KernelInstances.Join(producer) # 0) OR (KernelInstances.Join(consumer) # 0) THEN RETURN 1 END;
	IF (consumer.result # Total) OR (producer.result # Total) THEN RETURN 2 END;
	NEW(pipe); NEW(producer, pipe);
	(* Get at least one byte before abandoning the reader. Total exceeds pipe
	   capacity even after this read, so the producer cannot finish unaided. *)
	IF pipe.Read(buf, 0, 1) # 1 THEN RETURN 4 END;
	pipe.CloseRead;
	IF (KernelInstances.Join(producer) # 0) OR (producer.result # P.BrokenPipe) THEN RETURN 5 END;
	RETURN 0
END Check;

PROCEDURE {OPENING} Start;
BEGIN {UNCOOPERATIVE, UNCHECKED} Sys.ExitThread(Check()) END Start;

END PipeProbe.
