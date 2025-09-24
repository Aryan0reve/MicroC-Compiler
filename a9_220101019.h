#ifndef A9_220101019_H
#define A9_220101019_H

/* Type definitions */
typedef enum
{
    TYPE_VOID,
    TYPE_CHAR,
    TYPE_INT,
    TYPE_FLOAT,
    TYPE_BOOL,
    TYPE_PTR,
    TYPE_ARRAY,
    TYPE_FUNC
} DataType;

typedef enum
{
    KIND_GLOBAL,
    KIND_LOCAL,
    KIND_PARAM,
    KIND_FUNCTION,
    KIND_TEMP
} SymbolKind;

/* Forward declarations */
typedef struct SymbolEntry SymbolEntry;
typedef struct SymbolTable SymbolTable;
typedef struct Quad Quad;

#endif /* A9_220101019_H */
