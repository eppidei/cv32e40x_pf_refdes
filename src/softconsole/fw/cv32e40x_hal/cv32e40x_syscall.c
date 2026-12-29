/*******************************************************************************
 * @file cv32e40x_syscall.c
 * @brief Newlib C library system call stubs and optional CoreUARTapb STDIO
 *        retargeting (enable via -DMSCC_STDIO_THRU_CORE_UART_APB).
 ******************************************************************************/
#include <stddef.h>
#include <stdint.h>
#include <unistd.h>
#include <errno.h>
#include <sys/stat.h>
#include <sys/times.h>
#include "cv32e40x_hal.h"

#ifdef MSCC_STDIO_THRU_CORE_UART_APB
#include <string.h>
#ifndef LEGACY_DIR_STRUCTURE
#include "drivers/fpga_ip/CoreUARTapb/core_uart_apb.h"
#else
#include "core_uart_apb.h"
#endif
#endif /* MSCC_STDIO_THRU_CORE_UART_APB */

#ifdef __cplusplus
extern "C" {
#endif

#ifdef MSCC_STDIO_THRU_CORE_UART_APB
static UART_instance_t g_stdio_uart;
static int g_stdio_uart_init_done = 0;

static void stdio_uart_ensure_init(void)
{
    if (!g_stdio_uart_init_done) {
        UART_init(&g_stdio_uart,
                  MSCC_STDIO_UART_BASE_ADDR,
                  (uint16_t)(((SYS_CLK_FREQ / (16UL * MSCC_STDIO_BAUD_VALUE)) - 1UL)),
                  (DATA_8_BITS | NO_PARITY));
        g_stdio_uart_init_done = 1;
    }
}

int sendchar(int ch)
{
    uint8_t byte = (uint8_t)ch;
    stdio_uart_ensure_init();
    UART_send(&g_stdio_uart, &byte, 1U);
    return ch;
}

int getachar(void)
{
    uint8_t rx_size = 0U;
    uint8_t rx_byte = 0U;
    stdio_uart_ensure_init();
    do {
        rx_size = (uint8_t)UART_get_rx(&g_stdio_uart, &rx_byte, 1U);
    } while (rx_size == 0U);
    return (int)rx_byte;
}
#endif /* MSCC_STDIO_THRU_CORE_UART_APB */

#undef errno
extern int errno;

static char *__env[1] = { 0 };
char **environ = __env;

static int syscall_stub_err(int err)
{
    errno = err;
    return -1;
}

#ifdef GDB_TESTING
void __attribute__((optimize("O0"))) _exit(int code)
#else
void _exit(int code)
#endif
{
    (void)code;
    while (1) {}
}

void *_sbrk(ptrdiff_t incr)
{
    extern char _end;
    extern char _heap_end;
    extern char __heap_start;
    extern char __heap_end;
    static char *curbrk = &_end;

    ASSERT(&__heap_end > &__heap_start);

    if (((curbrk + incr) < &_end) || ((curbrk + incr) > &_heap_end)) {
        errno = ENOMEM;
        return (void *)-1;
    }

    char *prev_brk = curbrk;
    curbrk += incr;
    ASSERT(curbrk <= &__heap_end);
    return (void *)prev_brk;
}

int _isatty(int fd)
{
    if ((fd >= 0) && (fd <= 2)) {
        return 1;
    }
    errno = EBADF;
    return 0;
}

int _open(const char *name, int flags, int mode)
{
    (void)name; (void)flags; (void)mode;
    return syscall_stub_err(ENOENT);
}

int _close(int fd)
{
    (void)fd;
    return syscall_stub_err(EBADF);
}

int _fstat(int fd, struct stat *st)
{
    if (_isatty(fd) && (st != NULL)) {
        st->st_mode = S_IFCHR;
        return 0;
    }
    return syscall_stub_err(EBADF);
}

off_t _lseek(int fd, off_t ptr, int dir)
{
    (void)ptr; (void)dir;
    if (_isatty(fd)) {
        return 0;
    }
    return (off_t)syscall_stub_err(EBADF);
}

ssize_t _read(int fd, void *ptr, size_t len)
{
#ifdef MSCC_STDIO_THRU_CORE_UART_APB
    if (_isatty(fd) && (ptr != NULL)) {
        char *buf = (char *)ptr;
        size_t count;
        for (count = 0U; count < len; count++) {
            buf[count] = (char)getachar();
            sendchar((int)buf[count]);
            if ((buf[count] == '\r') || (buf[count] == '\n')) {
                buf[count] = '\n';
                return (ssize_t)(count + 1U);
            }
        }
        return (ssize_t)count;
    }
#else
    (void)fd; (void)ptr; (void)len;
#endif
    return (ssize_t)syscall_stub_err(EBADF);
}

ssize_t _write(int fd, const void *ptr, size_t len)
{
#ifdef MSCC_STDIO_THRU_CORE_UART_APB
    if (_isatty(fd) && (ptr != NULL)) {
        const char *buf = (const char *)ptr;
        for (size_t i = 0U; i < len; i++) {
            if (buf[i] == '\n') {
                sendchar('\r');
            }
            sendchar((int)buf[i]);
        }
        errno = 0;
        return (ssize_t)len;
    }
#else
    (void)fd; (void)ptr; (void)len;
#endif
    return (ssize_t)syscall_stub_err(EBADF);
}

int _getpid(void) { return 1; }
int _kill(int pid, int sig) { (void)pid; (void)sig; return syscall_stub_err(EINVAL); }

#ifdef __cplusplus
}
#endif
