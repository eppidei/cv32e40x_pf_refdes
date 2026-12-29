/*******************************************************************************
 * @file cv32e40x_init.c
 * @brief C entry hook invoked after .sdata/.data/.bss initialization.
 ******************************************************************************/
#include <unistd.h>

#ifdef __cplusplus
extern "C" {
#endif

extern int main(void);

void _init(void)
{
    int code = main();
    _exit(code);
}

void _fini(void)
{
}

#ifdef __cplusplus
}
#endif
