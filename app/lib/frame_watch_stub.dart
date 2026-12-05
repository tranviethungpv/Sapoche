/// Native platforms get frame timings from Flutter directly; Long Tasks is browser-only.
void Function()? watchLongTasks(void Function(int durationMs) onTask) => null;
