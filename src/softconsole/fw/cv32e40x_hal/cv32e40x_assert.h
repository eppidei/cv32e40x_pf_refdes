/*******************************************************************************
 * @file cv32e40x_assert.h
 * @brief Assertion macro for CV32E40X HAL (compatible with miv_rv32_assert.h).
 ******************************************************************************/
#ifndef CV32E40X_ASSERT_H
#define CV32E40X_ASSERT_H

#ifdef __cplusplus
extern "C" {
#endif

#if defined(NDEBUG)
#define ASSERT(CHECK)
#else
#define ASSERT(CHECK) \
    do { \
        if (!(CHECK)) { \
            __asm__ volatile ("ebreak"); \
            while (1) {} \
        } \
    } while (0);
#endif

#ifdef __cplusplus
}
#endif

#endif /* CV32E40X_ASSERT_H */
