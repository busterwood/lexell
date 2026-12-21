/* The worker Cell's user-callback stack (design/cells.md 7 and 11).

   Included once from cell_worker.inc in the cell build (-DRT_CELLS), after
   rt_cell_set_stack and before rt_cell_body. rt_cell_enter has already
   installed this thread's %gs base and PKRU, so rt_mmap_keyed_flags maps the
   new stack with the Cell's own protection key and records it in
   rt_cell.regions. The worker's OS stack (key 0, saved jb) only runs the
   trampoline and reclamation.

   The mapping is [lower guard | usable stack]: the guard is PROT_NONE and the
   usable part grows down to it. A stack overflow is therefore a fault in a
   keyed mapping, which rt_cell_signal_fault reports as RT_CS_STACK and
   rt_cell_leave unmaps in bulk with the rest of the Cell's regions.

   On a normal return, rt_cell_stack_call restores the OS stack pointer before
   rt_cell_call unmaps the mapping. On a signal or a containment longjmp, the
   setjmp target pub->jb was saved by rt_cell_body on the OS stack; it bypasses
   rt_cell_stack_call entirely and reclamation never depends on this stack.

   rt_root.stk is the mapping base (guard at base), so rt_switch hands that
   base to rt_cell_set_stack when a coroutine returns to the root task.
   lxllib_task_stack_left uses a fixed RT_GUARD (4 KiB) offset for any
   non-null task stack; with the 64 KiB default guard it over-reports the
   root's free stack by 60 KiB. Compile with -DRT_CS_ROOT_GUARD=4096 if exact
   stackLeft accounting is needed without changing rt.c. */

#ifndef RT_CELL_STACK_INC
#define RT_CELL_STACK_INC

#ifndef RT_CS_ROOT_STACK
#define RT_CS_ROOT_STACK ((size_t)8 << 20)       /* usable bytes */
#endif
#ifndef RT_CS_ROOT_GUARD
#define RT_CS_ROOT_GUARD ((size_t)64 << 10)      /* lower PROT_NONE guard */
#endif
#define RT_CS_ROOT_MAP (RT_CS_ROOT_STACK + RT_CS_ROOT_GUARD)
#define RT_CS_ROOT_FLAGS 0x4022                  /* MAP_PRIVATE|MAP_ANONYMOUS|MAP_NORESERVE */

/* SysV x86-64: rt_cell_stack_call(run, arg, top) switches rsp to top (rounded
   down to 16 bytes), calls run(arg), and after a normal return restores the
   caller's rsp and returns run's result in rax. r12 (callee-saved) carries the
   OS rsp across run; no cleanup state lives on the new stack. */
__asm__(
".pushsection .text.rt_cell_stack_call,\"ax\",@progbits\n"
".p2align 4\n"
".globl rt_cell_stack_call\n"
".type rt_cell_stack_call,@function\n"
"rt_cell_stack_call:\n"
"\tpushq %r12\n"
"\tmovq %rsp, %r12\n"
"\tmovq %rdi, %rax\n"
"\tmovq %rsi, %rdi\n"
"\tandq $-16, %rdx\n"
"\tmovq %rdx, %rsp\n"
"\tcall *%rax\n"
"\tmovq %r12, %rsp\n"
"\tpopq %r12\n"
"\tret\n"
".size rt_cell_stack_call, .-rt_cell_stack_call\n"
".popsection\n");

extern void* rt_cell_stack_call(void* (*run)(void*), void* arg, char* top);

/* Run run(arg) on a keyed, guarded root stack for this Cell. rt_root.stk,
   rt_stack_top/max and the key-0 guard mirror (pub->root_stk/cur_stk) describe
   the new mapping while run executes, so rt_switch restores the root mapping's
   guard when a coroutine yields back to the root task. On a normal return the
   previous accounting is restored before the mapping is released. */
static __attribute__((unused)) void* rt_cell_call(void* (*run)(void*), void* arg) {
    char* stk = (char*)rt_mmap_keyed_flags(RT_CS_ROOT_MAP, 3, RT_CS_ROOT_FLAGS, -1, 0);
    if (!stk) rt_trap(2, "out of memory (a cell's root stack)", "runtime");
    if (SYS(10, stk, RT_CS_ROOT_GUARD, 0) != 0) {      /* mprotect: guard PROT_NONE */
        rt_munmap_keyed(stk, RT_CS_ROOT_MAP);
        rt_trap(2, "out of memory (a cell's root stack guard)", "runtime");
    }
    char* top = stk + RT_CS_ROOT_GUARD + RT_CS_ROOT_STACK;
    char* prev_stk = rt_root.stk;
    char* prev_top = rt_stack_top;
    size_t prev_max = rt_stack_max;
    rt_cellpub* pub = RTC()->pub;
    uint64_t prev_pub_stk = pub ? __atomic_load_n(&pub->root_stk, __ATOMIC_ACQUIRE) : 0;

    rt_root.stk = stk;
    rt_stack_top = top;
    rt_stack_max = RT_CS_ROOT_STACK;
    if (pub) __atomic_store_n(&pub->root_stk, (uint64_t)(uintptr_t)stk, __ATOMIC_RELEASE);
    rt_cell_set_stack(stk);

    void* r = rt_cell_stack_call(run, arg, top);

    rt_root.stk = prev_stk;
    rt_stack_top = prev_top;
    rt_stack_max = prev_max;
    if (pub) __atomic_store_n(&pub->root_stk, prev_pub_stk, __ATOMIC_RELEASE);
    rt_cell_set_stack(prev_stk);
    rt_munmap_keyed(stk, RT_CS_ROOT_MAP);
    return r;
}

#endif /* RT_CELL_STACK_INC */
