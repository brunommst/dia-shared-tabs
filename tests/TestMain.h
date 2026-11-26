#import <Foundation/Foundation.h>

void STRegisterTest(const char *name, void (*fn)(void));
void STFail(const char *file, int line, NSString *message);

#define ST_TEST(name)                                                                \
    static void name(void);                                                         \
    __attribute__((constructor)) static void name##_register(void) { STRegisterTest(#name, name); } \
    static void name(void)

#define ST_ASSERT(cond) \
    do { if (!(cond)) STFail(__FILE__, __LINE__, @"assert failed: " #cond); } while (0)

#define ST_ASSERT_EQ(a, b)                                                                              \
    do {                                                                                                \
        id st_a = (a), st_b = (b);                                                                      \
        if (!(st_a == st_b || [st_a isEqual:st_b]))                                                     \
            STFail(__FILE__, __LINE__, [NSString stringWithFormat:@"%s == %s: got %@ vs %@", #a, #b, st_a, st_b]); \
    } while (0)

#define ST_ASSERT_EQ_NUM(a, b)                                                                         \
    do {                                                                                                \
        double st_a = (double)(a), st_b = (double)(b);                                                  \
        if (st_a != st_b) STFail(__FILE__, __LINE__, [NSString stringWithFormat:@"%s == %s: got %g vs %g", #a, #b, st_a, st_b]); \
    } while (0)
