/*
 * Checkpoint 3: the loader. You write this file.
 *
 * The interface is loader.h (Lecture 9, Exercise 8). You may use the
 * tape driver (tape.h), the image format (image.h), uart.h for
 * loader_list(), and your CP2 process_create().
 *
 * loader_load(): find the program by name on the tape, check its header,
 * copy file_size bytes to the load region, zero bss_size bytes after
 * them, execute fence.i, and create a READY process whose first
 * instruction is load_addr + entry_offset. Return LOAD_OK or the reason
 * for refusing (enum load_result).
 */

#include "image.h"
#include "loader.h"
#include "process.h"
#include "tape.h"
#include "uart.h"

int loader_load(const char *name, struct process *process)
{
    (void)name;
    (void)process;
    /* TODO */
    return LOAD_NOT_FOUND;
}

/* One line per program on the tape, for the shell's `list`. */
void loader_list(void)
{
    /* TODO */
}

/* A short text for every value of enum load_result. */
const char *loader_error(int result)
{
    (void)result;
    /* TODO */
    return "unknown error";
}
