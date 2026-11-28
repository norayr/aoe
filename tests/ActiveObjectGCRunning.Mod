MODULE ActiveObjectGCRunning;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT Commands, Heaps;

CONST WorkerCount = 8; GarbagePerCycle = 10000; Cycles = 3;

TYPE
	Payload = POINTER TO RECORD value: SIGNED32 END;

	Coordinator = OBJECT
	VAR started, finished: SIGNED32; stopping: BOOLEAN;

		PROCEDURE Start;
		BEGIN {EXCLUSIVE} INC(started) END Start;

		PROCEDURE WaitForStart;
		BEGIN {EXCLUSIVE} AWAIT(started = WorkerCount) END WaitForStart;

		PROCEDURE Continue(): BOOLEAN;
		BEGIN {EXCLUSIVE} RETURN ~stopping END Continue;

		PROCEDURE Stop;
		BEGIN {EXCLUSIVE} stopping := TRUE END Stop;

		PROCEDURE Finish;
		BEGIN {EXCLUSIVE} INC(finished) END Finish;

		PROCEDURE WaitForFinish;
		BEGIN {EXCLUSIVE} AWAIT(finished = WorkerCount) END WaitForFinish;
	END Coordinator;

	Worker = OBJECT
	VAR coordinator: Coordinator; number: SIGNED32;

		PROCEDURE &Init(coordinator: Coordinator; number: SIGNED32);
		BEGIN SELF.coordinator := coordinator; SELF.number := number END Init;

		PROCEDURE Work;
		VAR payload: Payload;
		BEGIN
			NEW(payload); payload.value := number;
			coordinator.Start;
			WHILE coordinator.Continue() DO
				ASSERT(payload.value = number);
			END;
			ASSERT(payload.value = number);
			coordinator.Finish;
		END Work;

		BEGIN {ACTIVE} Work;
	END Worker;

PROCEDURE Run*(context: Commands.Context);
VAR coordinator: Coordinator; workers: ARRAY WorkerCount OF Worker;
	garbage: Payload; i, cycle: SIGNED32;
BEGIN
	NEW(coordinator);
	FOR i := 0 TO WorkerCount-1 DO NEW(workers[i], coordinator, i) END;
	coordinator.WaitForStart;
	(* Workers continue running and retain their payloads on their stacks. *)
	FOR cycle := 1 TO Cycles DO
		Heaps.InvokeGC;
		FOR i := 1 TO GarbagePerCycle DO NEW(garbage); garbage.value := i END;
	END;
	coordinator.Stop;
	coordinator.WaitForFinish;
	context.out.String("active object running GC passed"); context.out.Ln;
END Run;

END ActiveObjectGCRunning.
