%{
/*
 * Attributes for grammar symbols:
 * 
 * TERMINALS:
 * - IDENTIFIER: str (lexeme name) - Holds the actual identifier string
 * - INTEGER_CONSTANT: num (value) - Holds the integer value
 * - FLOATING_CONSTANT: fnum (value) - Holds the floating point value
 * - CHARACTER_CONSTANT: ch (value) - Holds the character value
 * - STRING_LITERAL: str (value) - Holds the string literal
 * 
 * NON-TERMINALS:
 * - expression: place (temp variable), type (data type), code (3-address code)
 * - statement: next (next instruction), code (3-address code)
 * - declaration: type (data type), code (3-address code)
 * - type_specifier: type (data type)
 * - declarator: name (identifier), type (data type), size (for arrays)
 * - function_definition: name (function name), type (return type), params (parameter list)
 * 
 * INHERITED ATTRIBUTES:
 * - declarator inherits type from type_specifier
 * - statement inherits next from parent statement
 * - expression inherits context from parent expression (for type checking)
 */

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdarg.h>
#include <errno.h>
#include "a9_220101019.h"  // Include the shared header

extern int yylex();
extern int line_num;
extern FILE *yyin;
void yyerror(const char *s);



// Symbol table entry structure
typedef struct SymbolEntry {
    char *name;
    DataType type;
    DataType base_type;  // For pointers and arrays
    int size;            // Size in bytes
    int offset;          // Offset from base pointer
    int array_size;      // For arrays, number of elements
    SymbolKind kind;
    struct SymbolTable *nested_table; // For functions
    struct SymbolEntry *next;
} SymbolEntry;

// Symbol table structure
typedef struct SymbolTable {
    char *name;
    SymbolEntry *entries;
    struct SymbolTable *parent;
    int size;       // Total size of variables in this scope
    int temp_count; // Counter for temporary variables
} SymbolTable;

// Quad structure for 3-address code
typedef struct Quad {
    char *op;
    char *arg1;
    char *arg2;
    char *result;
} Quad;


// Expression attributes
typedef struct {
    char *place;    // Temporary variable holding the result
    DataType type;  // Type of the expression
    char *code;     // Generated 3-address code
    int is_lvalue;  // Whether expression can be on left side of assignment
    int array_size; // For array expressions
} ExprAttr;

// Statement attributes
typedef struct {
    char *code;     // Generated 3-address code
    int next;       // Next instruction after this statement
    int begin;      // Beginning instruction of this statement (for loops)
} StmtAttr;

// Global variables
SymbolTable *current_table;
SymbolTable *global_table;
Quad *quad_array;
int quad_index = 100;    // Start quad index from 100
int temp_var_count = 1;  // For generating temporary variables
char *current_function;  // Current function being processed
DataType current_type;   // Current type being processed

// Function prototypes
SymbolTable* create_symbol_table(char *name, SymbolTable *parent);
SymbolEntry* lookup_symbol(char *name, SymbolTable *table, int search_parent);
SymbolEntry* insert_symbol(char *name, DataType type, DataType base_type, SymbolKind kind, int array_size);
char* new_temp();
int emit(char *op, char *arg1, char *arg2, char *result);
char* concat_code(char *code1, char *code2);
void print_symbol_table(SymbolTable *table, FILE *fp);
void print_quad_array(FILE *fp);
char* get_type_str(DataType type);
int get_type_size(DataType type);
ExprAttr* create_expr_attr();
StmtAttr* create_stmt_attr();
char* int_to_str(int value);
char* float_to_str(float value);
char* char_to_str(char value);

// Implementation of helper functions
SymbolTable* create_symbol_table(char *name, SymbolTable *parent) {
    SymbolTable *table = (SymbolTable*)malloc(sizeof(SymbolTable));
    table->name = strdup(name);
    table->entries = NULL;
    table->parent = parent;
    table->size = 0;
    table->temp_count = 0;
    return table;
}

SymbolEntry* lookup_symbol(char *name, SymbolTable *table, int search_parent) {
    if (!table) return NULL;
    
    SymbolEntry *entry = table->entries;
    while (entry) {
        if (strcmp(entry->name, name) == 0) {
            return entry;
        }
        entry = entry->next;
    }
    
    if (search_parent && table->parent) {
        return lookup_symbol(name, table->parent, search_parent);
    }
    
    return NULL;
}

SymbolEntry* insert_symbol(char *name, DataType type, DataType base_type, SymbolKind kind, int array_size) {
    // Check if symbol already exists in current scope
    SymbolEntry *existing = lookup_symbol(name, current_table, 0);
    if (existing) {
        fprintf(stderr, "Error: Symbol '%s' already defined in current scope\n", name);
        return existing;
    }
    
    // Create new symbol entry
    SymbolEntry *entry = (SymbolEntry*)malloc(sizeof(SymbolEntry));
    entry->name = strdup(name);
    entry->type = type;
    entry->base_type = base_type;
    entry->kind = kind;
    entry->array_size = array_size;
    
    // Calculate size and offset
    if (type == TYPE_ARRAY) {
        entry->size = get_type_size(base_type) * array_size;
    } else {
        entry->size = get_type_size(type);
    }
    
    entry->offset = current_table->size;
    current_table->size += entry->size;
    
    entry->nested_table = NULL;
    entry->next = NULL;
    
    // Add to end of symbol table list to maintain declaration order
    if (current_table->entries == NULL) {
        current_table->entries = entry;
    } else {
        SymbolEntry *last = current_table->entries;
        while (last->next != NULL) {
            last = last->next;
        }
        last->next = entry;
    }
    
    return entry;
}


char* new_temp() {
    char *temp = (char*)malloc(10);
    sprintf(temp, "t%d", temp_var_count++);
    
    // Add to symbol table
    insert_symbol(temp, current_type, TYPE_VOID, KIND_TEMP, 0);
    
    return temp;
}
int emit(char *op, char *arg1, char *arg2, char *result) {
    static int quad_array_size = 0;
    (void)quad_array_size;  // Suppress unused variable warning
    
    static int quad_array_capacity = 100;
    
    if (quad_index >= quad_array_capacity) {
        quad_array_capacity *= 2;
        quad_array = (Quad*)realloc(quad_array, quad_array_capacity * sizeof(Quad));
    }
    
    quad_array[quad_index].op = op ? strdup(op) : NULL;
    quad_array[quad_index].arg1 = arg1 ? strdup(arg1) : NULL;
    quad_array[quad_index].arg2 = arg2 ? strdup(arg2) : NULL;
    quad_array[quad_index].result = result ? strdup(result) : NULL;
    
    return quad_index++;
}


char* concat_code(char *code1, char *code2) {
    if (!code1) return code2;
    if (!code2) return code1;
    
    char *result = (char*)malloc(strlen(code1) + strlen(code2) + 1);
    strcpy(result, code1);
    strcat(result, code2);
    
    free(code1);
    free(code2);
    
    return result;
}
void print_symbol_table(SymbolTable *table, FILE *fp) {
    if (!table) return;
    
    // Skip printing empty tables (except the global table)
    if (table->entries == NULL && strcmp(table->name, "global") != 0) {
        return;
    }
    
    fprintf(fp, "Symbol Table: %s\n", table->name);
    fprintf(fp, "----------------------------------------\n");
    fprintf(fp, "%-15s %-10s %-10s %-10s %-10s %-10s\n", 
            "Name", "Type", "Base Type", "Size", "Offset", "Kind");
    fprintf(fp, "----------------------------------------\n");
    
    SymbolEntry *entry = table->entries;
    while (entry) {
        fprintf(fp, "%-15s %-10s %-10s %-10d %-10d %-10s\n",
                entry->name,
                get_type_str(entry->type),
                get_type_str(entry->base_type),
                entry->size,
                entry->offset,
                entry->kind == KIND_GLOBAL ? "global" :
                entry->kind == KIND_LOCAL ? "local" :
                entry->kind == KIND_PARAM ? "param" :
                entry->kind == KIND_FUNCTION ? "function" : "temp");
        
        entry = entry->next;
    }
    
    fprintf(fp, "----------------------------------------\n\n");
    
    // Print nested tables
    entry = table->entries;
    while (entry) {
        if (entry->nested_table) {
            print_symbol_table(entry->nested_table, fp);
        }
        entry = entry->next;
    }
}



void print_quad_array(FILE *fp) {
    fprintf(fp, "Quad Array:\n");
    fprintf(fp, "----------------------------------------\n");
    fprintf(fp, "%-5s %-10s %-10s %-10s %-10s\n", 
            "Index", "Op", "Arg1", "Arg2", "Result");
    fprintf(fp, "----------------------------------------\n");
    
    for (int i = 100; i < quad_index; i++) {
        fprintf(fp, "L%-4d %-10s %-10s %-10s %-10s\n",
                i,
                quad_array[i].op ? quad_array[i].op : "",
                quad_array[i].arg1 ? quad_array[i].arg1 : "",
                quad_array[i].arg2 ? quad_array[i].arg2 : "",
                quad_array[i].result ? quad_array[i].result : "");
    }
    
    fprintf(fp, "----------------------------------------\n");
}

char* get_type_str(DataType type) {
    switch (type) {
        case TYPE_VOID: return "void";
        case TYPE_CHAR: return "char";
        case TYPE_INT: return "integer";  
        case TYPE_FLOAT: return "float";
        case TYPE_BOOL: return "bool";
        case TYPE_PTR: return "ptr";
        case TYPE_ARRAY: return "array";
        case TYPE_FUNC: return "function";
        default: return "unknown";
    }
}


int get_type_size(DataType type) {
    switch (type) {
        case TYPE_VOID: return 0;
        case TYPE_CHAR: return 1;
        case TYPE_INT: return 4;
        case TYPE_FLOAT: return 8;
        case TYPE_BOOL: return 1;
        case TYPE_PTR: return 4;  // Assuming 32-bit pointers
        default: return 0;
    }
}

ExprAttr* create_expr_attr() {
    ExprAttr *attr = (ExprAttr*)malloc(sizeof(ExprAttr));
    attr->place = NULL;
    attr->code = NULL;
    attr->is_lvalue = 0;
    attr->array_size = 0;
    return attr;
}

StmtAttr* create_stmt_attr() {
    StmtAttr *attr = (StmtAttr*)malloc(sizeof(StmtAttr));
    attr->code = NULL;
    attr->next = 0;
    attr->begin = 0;
    return attr;
}

char* int_to_str(int value) {
    char *str = (char*)malloc(20);
    sprintf(str, "%d", value);
    return str;
}

char* float_to_str(float value) {
    char *str = (char*)malloc(20);
    sprintf(str, "%f", value);
    return str;
}

char* char_to_str(char value) {
    char *str = (char*)malloc(5);
    sprintf(str, "'%c'", value);
    return str;
}

%}

%union {
    int num;
    float fnum;
    char ch;
    char *str;
    struct {
        char *place;
        DataType type;
        char *code;
        int is_lvalue;
        int array_size;
        DataType base_type;
    } expr;
    struct {
        char *code;
        int next;  // Make sure this field exists
        int begin;
    } stmt;
    struct {
        DataType type;
        DataType base_type;
        char *name;
        int array_size;
    } decl;
    DataType type;
}


%token BEGIN_BLOCK END_BLOCK
%token <str> IDENTIFIER
%token <num> INTEGER_CONSTANT
%token <fnum> FLOATING_CONSTANT
%token <ch> CHARACTER_CONSTANT
%token <str> STRING_LITERAL

%token INT FLOAT CHAR VOID
%token IF ELSE FOR RETURN WHILE DO

%token INC_OP DEC_OP PTR_OP LEFT_OP RIGHT_OP LE_OP GE_OP EQ_OP NE_OP
%token AND_OP OR_OP

%type <expr> primary_expression postfix_expression unary_expression
%type <expr> multiplicative_expression additive_expression shift_expression
%type <expr> relational_expression equality_expression
%type <expr> logical_and_expression logical_or_expression conditional_expression
%type <expr> assignment_expression expression constant_expression
%type <expr> expression_statement

%type <stmt> statement compound_statement selection_statement
%type <stmt> iteration_statement jump_statement block_item_list

%type <stmt> block_item


%type <decl> declarator direct_declarator init_declarator
%type <decl> parameter_declaration

%type <type> type_specifier
%type <expr> initializer

%start translation_unit

%%

primary_expression
    : IDENTIFIER
        {
            $$.place = $1;
            $$.code = strdup("");
            
            // Look up the identifier in symbol table
            SymbolEntry *entry = lookup_symbol($1, current_table, 1);
            if (entry) {
                $$.type = entry->type;
                $$.is_lvalue = 1;
                if (entry->type == TYPE_ARRAY) {
                    $$.type = TYPE_PTR;
                    $$.base_type = entry->base_type;
                    $$.array_size = entry->array_size;
                }
            } else {
                fprintf(stderr, "Error: Undeclared identifier '%s'\n", $1);
                $$.type = TYPE_INT; // Default to int to continue parsing
            }
        }
    | INTEGER_CONSTANT
        {
            char temp[20];
            sprintf(temp, "%d", $1);
            $$.place = strdup(temp);
            $$.type = TYPE_INT;
            $$.code = strdup("");
            $$.is_lvalue = 0;
        }
    | FLOATING_CONSTANT
        {
            char temp[30];
            sprintf(temp, "%f", $1);
            $$.place = strdup(temp);
            $$.type = TYPE_FLOAT;
            $$.code = strdup("");
            $$.is_lvalue = 0;
        }
    | CHARACTER_CONSTANT
        {
            char temp[5];
            sprintf(temp, "'%c'", $1);
            $$.place = strdup(temp);
            $$.type = TYPE_CHAR;
            $$.code = strdup("");
            $$.is_lvalue = 0;
        }
    | STRING_LITERAL
        {
            $$.place = $1;
            $$.type = TYPE_PTR;
            $$.base_type = TYPE_CHAR;
            $$.code = strdup("");
            $$.is_lvalue = 0;
        }
    | '(' expression ')'
        {
            $$ = $2;
        }
    ;

postfix_expression
    : primary_expression
        {
            $$ = $1;
        }
    | postfix_expression '[' expression ']'
        {
            $$.place = new_temp();
            $$.type = $1.base_type;
            $$.is_lvalue = 1;
            
            char *index_temp = new_temp();
            (void)index_temp;  // Suppress unused variable warning
            char *offset_temp = new_temp();
            
            // Calculate offset: index * element_size
            char element_size[10];
            sprintf(element_size, "%d", get_type_size($1.base_type));
            
            char *code1 = (char*)malloc(1000);
            sprintf(code1, "%s\n", $1.code);
            char *code2 = (char*)malloc(1000);
            sprintf(code2, "%s\n", $3.code);
            char *code3 = (char*)malloc(1000);
            sprintf(code3, "L%d: %s = %s * %s\n", 
                    quad_index, offset_temp, $3.place, element_size);
            emit("*", $3.place, element_size, offset_temp);
            
            char *code4 = (char*)malloc(1000);
            sprintf(code4, "L%d: %s = %s[%s]\n", 
                    quad_index, $$.place, $1.place, offset_temp);
            emit("[]", $1.place, offset_temp, $$.place);
            
            $$.code = concat_code(code1, code2);
            $$.code = concat_code($$.code, code3);
            $$.code = concat_code($$.code, code4);
        }
    | postfix_expression '(' ')'
        {
            $$.place = new_temp();
            $$.type = TYPE_INT; // Assume int return type for now
            $$.is_lvalue = 0;
            
            char *code = (char*)malloc(1000);
            sprintf(code, "%s\nL%d: %s = call %s, 0\n", 
                    $1.code, quad_index, $$.place, $1.place);
            emit("call", $1.place, "0", $$.place);
            
            $$.code = code;
        }
    | postfix_expression '(' argument_expression_list ')'
        {
            // This will be handled in the argument_expression_list rule
        }
    ;

argument_expression_list
    : assignment_expression
        {
            // Emit param instruction
            emit("param", $1.place, NULL, NULL);
        }
    | argument_expression_list ',' assignment_expression
        {
            // Emit param instruction for the next argument
            emit("param", $3.place, NULL, NULL);
        }
    ;

unary_expression
    : postfix_expression
        {
            $$ = $1;
        }
    | '+' unary_expression
        {
            $$ = $2; // Unary plus doesn't change the value
        }
    | '-' unary_expression
        {
            $$.place = new_temp();
            $$.type = $2.type;
            $$.is_lvalue = 0;
            
            char *code = (char*)malloc(1000);
            sprintf(code, "%s\nL%d: %s = - %s\n", 
                    $2.code, quad_index, $$.place, $2.place);
            emit("-", $2.place, NULL, $$.place);
            
            $$.code = code;
        }
    | '!' unary_expression
        {
            $$.place = new_temp();
            $$.type = TYPE_BOOL;
            $$.is_lvalue = 0;
            
            char *code = (char*)malloc(1000);
            sprintf(code, "%s\nL%d: %s = ! %s\n", 
                    $2.code, quad_index, $$.place, $2.place);
            emit("!", $2.place, NULL, $$.place);
            
            $$.code = code;
        }
    | '&' unary_expression
        {
            if (!$2.is_lvalue) {
                fprintf(stderr, "Error: Cannot take address of non-lvalue\n");
            }
            
            $$.place = new_temp();
            $$.type = TYPE_PTR;
            $$.base_type = $2.type;
            $$.is_lvalue = 0;
            
            char *code = (char*)malloc(1000);
            sprintf(code, "%s\nL%d: %s = & %s\n", 
                    $2.code, quad_index, $$.place, $2.place);
            emit("&", $2.place, NULL, $$.place);
            
            $$.code = code;
        }
    | '*' unary_expression
        {
            if ($2.type != TYPE_PTR) {
                fprintf(stderr, "Error: Cannot dereference non-pointer\n");
            }
            
            $$.place = new_temp();
            $$.type = $2.base_type;
            $$.is_lvalue = 1;
            
            char *code = (char*)malloc(1000);
            sprintf(code, "%s\nL%d: %s = * %s\n", 
                    $2.code, quad_index, $$.place, $2.place);
            emit("*", $2.place, NULL, $$.place);
            
            $$.code = code;
        }
    ;

multiplicative_expression
    : unary_expression
        {
            $$ = $1;
        }
    | multiplicative_expression '*' unary_expression
        {
            $$.place = new_temp();
            
            // Type promotion
            if ($1.type == TYPE_FLOAT || $3.type == TYPE_FLOAT) {
                $$.type = TYPE_FLOAT;
            } else {
                $$.type = TYPE_INT;
            }
            
            $$.is_lvalue = 0;
            
            char *code = (char*)malloc(1000);
            sprintf(code, "%s\n%s\nL%d: %s = %s * %s\n", 
                    $1.code, $3.code, quad_index, $$.place, $1.place, $3.place);
            emit("*", $1.place, $3.place, $$.place);
            
            $$.code = code;
        }
    | multiplicative_expression '/' unary_expression
        {
            $$.place = new_temp();
            
            // Type promotion
            if ($1.type == TYPE_FLOAT || $3.type == TYPE_FLOAT) {
                $$.type = TYPE_FLOAT;
            } else {
                $$.type = TYPE_INT;
            }
            
            $$.is_lvalue = 0;
            
            char *code = (char*)malloc(1000);
            sprintf(code, "%s\n%s\nL%d: %s = %s / %s\n", 
                    $1.code, $3.code, quad_index, $$.place, $1.place, $3.place);
            emit("/", $1.place, $3.place, $$.place);
            
            $$.code = code;
        }
    | multiplicative_expression '%' unary_expression
        {
            if ($1.type != TYPE_INT || $3.type != TYPE_INT) {
                fprintf(stderr, "Error: Modulo operator requires integer operands\n");
            }
            
            $$.place = new_temp();
            $$.type = TYPE_INT;
            $$.is_lvalue = 0;
            
            char *code = (char*)malloc(1000);
            sprintf(code, "%s\n%s\nL%d: %s = %s %% %s\n", 
                    $1.code, $3.code, quad_index, $$.place, $1.place, $3.place);
            emit("%", $1.place, $3.place, $$.place);
            
            $$.code = code;
        }
    ;

additive_expression
    : multiplicative_expression
        {
            $$ = $1;
        }
    | additive_expression '+' multiplicative_expression
        {
            $$.place = new_temp();
            
            // Type promotion
            if ($1.type == TYPE_FLOAT || $3.type == TYPE_FLOAT) {
                $$.type = TYPE_FLOAT;
            } else {
                $$.type = TYPE_INT;
            }
            
            $$.is_lvalue = 0;
            
            char *code = (char*)malloc(1000);
            sprintf(code, "%s\n%s\nL%d: %s = %s + %s\n", 
                    $1.code, $3.code, quad_index, $$.place, $1.place, $3.place);
            emit("+", $1.place, $3.place, $$.place);
            
            $$.code = code;
        }
    | additive_expression '-' multiplicative_expression
        {
            $$.place = new_temp();
            
            // Type promotion
            if ($1.type == TYPE_FLOAT || $3.type == TYPE_FLOAT) {
                $$.type = TYPE_FLOAT;
            } else {
                $$.type = TYPE_INT;
            }
            
            $$.is_lvalue = 0;
            
            char *code = (char*)malloc(1000);
            sprintf(code, "%s\n%s\nL%d: %s = %s - %s\n", 
                    $1.code, $3.code, quad_index, $$.place, $1.place, $3.place);
            emit("-", $1.place, $3.place, $$.place);
            
            $$.code = code;
        }
    ;

shift_expression
    : additive_expression
        {
            $$ = $1;
        }
    | shift_expression LEFT_OP additive_expression
        {
            if ($1.type != TYPE_INT || $3.type != TYPE_INT) {
                fprintf(stderr, "Error: Shift operators require integer operands\n");
            }
            
            $$.place = new_temp();
            $$.type = TYPE_INT;
            $$.is_lvalue = 0;
            
            char *code = (char*)malloc(1000);
            sprintf(code, "%s\n%s\nL%d: %s = %s << %s\n", 
                    $1.code, $3.code, quad_index, $$.place, $1.place, $3.place);
            emit("<<", $1.place, $3.place, $$.place);
            
            $$.code = code;
        }
    | shift_expression RIGHT_OP additive_expression
        {
            if ($1.type != TYPE_INT || $3.type != TYPE_INT) {
                fprintf(stderr, "Error: Shift operators require integer operands\n");
            }
            
            $$.place = new_temp();
            $$.type = TYPE_INT;
            $$.is_lvalue = 0;
            
            char *code = (char*)malloc(1000);
            sprintf(code, "%s\n%s\nL%d: %s = %s >> %s\n", 
                    $1.code, $3.code, quad_index, $$.place, $1.place, $3.place);
            emit(">>", $1.place, $3.place, $$.place);
            
            $$.code = code;
        }
    ;

relational_expression
    : shift_expression
        {
            $$ = $1;
        }
    | relational_expression '<' shift_expression
        {
            $$.place = new_temp();
            $$.type = TYPE_BOOL;
            $$.is_lvalue = 0;
            
            char *code = (char*)malloc(1000);
            sprintf(code, "%s\n%s\nL%d: %s = %s < %s\n", 
                    $1.code, $3.code, quad_index, $$.place, $1.place, $3.place);
            emit("<", $1.place, $3.place, $$.place);
            
            $$.code = code;
        }
    | relational_expression '>' shift_expression
        {
            $$.place = new_temp();
            $$.type = TYPE_BOOL;
            $$.is_lvalue = 0;
            
            char *code = (char*)malloc(1000);
            sprintf(code, "%s\n%s\nL%d: %s = %s > %s\n", 
                    $1.code, $3.code, quad_index, $$.place, $1.place, $3.place);
            emit(">", $1.place, $3.place, $$.place);
            
            $$.code = code;
        }
    | relational_expression LE_OP shift_expression
        {
            $$.place = new_temp();
            $$.type = TYPE_BOOL;
            $$.is_lvalue = 0;
            
            char *code = (char*)malloc(1000);
            sprintf(code, "%s\n%s\nL%d: %s = %s <= %s\n", 
                    $1.code, $3.code, quad_index, $$.place, $1.place, $3.place);
            emit("<=", $1.place, $3.place, $$.place);
            
            $$.code = code;
        }
    | relational_expression GE_OP shift_expression
        {
            $$.place = new_temp();
            $$.type = TYPE_BOOL;
            $$.is_lvalue = 0;
            
            char *code = (char*)malloc(1000);
            sprintf(code, "%s\n%s\nL%d: %s = %s >= %s\n", 
                    $1.code, $3.code, quad_index, $$.place, $1.place, $3.place);
            emit(">=", $1.place, $3.place, $$.place);
            
            $$.code = code;
        }
    ;

equality_expression
    : relational_expression
        {
            $$ = $1;
        }
    | equality_expression EQ_OP relational_expression
        {
            $$.place = new_temp();
            $$.type = TYPE_BOOL;
            $$.is_lvalue = 0;
            
            char *code = (char*)malloc(1000);
            sprintf(code, "%s\n%s\nL%d: %s = %s == %s\n", 
                    $1.code, $3.code, quad_index, $$.place, $1.place, $3.place);
            emit("==", $1.place, $3.place, $$.place);
            
            $$.code = code;
        }
    | equality_expression NE_OP relational_expression
        {
            $$.place = new_temp();
            $$.type = TYPE_BOOL;
            $$.is_lvalue = 0;
            
            char *code = (char*)malloc(1000);
            sprintf(code, "%s\n%s\nL%d: %s = %s != %s\n", 
                    $1.code, $3.code, quad_index, $$.place, $1.place, $3.place);
            emit("!=", $1.place, $3.place, $$.place);
            
            $$.code = code;
        }
    ;

logical_and_expression
    : equality_expression
        {
            $$ = $1;
        }
    | logical_and_expression AND_OP equality_expression
        {
            $$.place = new_temp();
            $$.type = TYPE_BOOL;
            $$.is_lvalue = 0;
            
            char *code = (char*)malloc(1000);
            sprintf(code, "%s\n%s\nL%d: %s = %s && %s\n", 
                    $1.code, $3.code, quad_index, $$.place, $1.place, $3.place);
            emit("&&", $1.place, $3.place, $$.place);
            
            $$.code = code;
        }
    ;

logical_or_expression
    : logical_and_expression
        {
            $$ = $1;
        }
    | logical_or_expression OR_OP logical_and_expression
        {
            $$.place = new_temp();
            $$.type = TYPE_BOOL;
            $$.is_lvalue = 0;
            
            char *code = (char*)malloc(1000);
            sprintf(code, "%s\n%s\nL%d: %s = %s || %s\n", 
                    $1.code, $3.code, quad_index, $$.place, $1.place, $3.place);
            emit("||", $1.place, $3.place, $$.place);
            
            $$.code = code;
        }
    ;

conditional_expression
    : logical_or_expression
        {
            $$ = $1;
        }
    | logical_or_expression '?' expression ':' conditional_expression
        {
            $$.place = new_temp();
            
            // Result type is the "higher" of the two types
            if ($3.type == TYPE_FLOAT || $5.type == TYPE_FLOAT) {
                $$.type = TYPE_FLOAT;
            } else {
                $$.type = $3.type;
            }
            
            $$.is_lvalue = 0;
            
            int true_label = quad_index;
            int false_label = quad_index + 1;
            int end_label = quad_index + 2;
            
            char *code = (char*)malloc(2000);
            sprintf(code, "%s\nL%d: if %s goto L%d\nL%d: goto L%d\nL%d: %s = %s\ngoto L%d\nL%d: %s = %s\nL%d:", 
                    $1.code, 
                    quad_index, $1.place, true_label + 3, 
                    quad_index + 1, false_label + 3,
                    true_label + 3, $$.place, $3.place,
                    end_label + 3,
                    false_label + 3, $$.place, $5.place,
                    end_label + 3);
            
            emit("if", $1.place, int_to_str(true_label + 3), NULL);
            emit("goto", int_to_str(false_label + 3), NULL, NULL);
            emit("=", $3.place, NULL, $$.place);
            emit("goto", int_to_str(end_label + 3), NULL, NULL);
            emit("=", $5.place, NULL, $$.place);
            emit("label", int_to_str(end_label + 3), NULL, NULL);
            
            $$.code = code;
        }
    ;

assignment_expression
    : conditional_expression
        {
            $$ = $1;
        }
    | unary_expression '=' assignment_expression
        {
            if (!$1.is_lvalue) {
                fprintf(stderr, "Error: Left side of assignment must be an lvalue\n");
            }
            
            $$.place = $1.place;
            $$.type = $1.type;
            $$.is_lvalue = 0;
            
            char *code = (char*)malloc(1000);
            sprintf(code, "%s\n%s\nL%d: %s = %s\n", 
                    $1.code, $3.code, quad_index, $1.place, $3.place);
            emit("=", $3.place, NULL, $1.place);
            
            $$.code = code;
        }
    ;

expression
    : assignment_expression
        {
            $$ = $1;
        }
    ;

constant_expression
    : conditional_expression
        {
            $$ = $1;
        }
    ;

declaration
    : type_specifier init_declarator ';'
        {
            // Declaration is handled in init_declarator
        }
    ;

init_declarator
    : declarator
        {
            $$ = $1;
        }
    | declarator '=' initializer
        {
            $$ = $1;
            
            // Emit assignment instruction
            emit("=", $3.place, NULL, $1.name);
        }
    ;

type_specifier
    : VOID
        {
            $$ = TYPE_VOID;
            current_type = TYPE_VOID;
        }
    | CHAR
        {
            $$ = TYPE_CHAR;
            current_type = TYPE_CHAR;
        }
    | INT  // This token now corresponds to "integer" in the lexer
        {
            $$ = TYPE_INT;
            current_type = TYPE_INT;
        }
    | FLOAT
        {
            $$ = TYPE_FLOAT;
            current_type = TYPE_FLOAT;
        }
    ;


declarator
    : direct_declarator
        {
            $$ = $1;
        }
    | '*' declarator
        {
            $$.type = TYPE_PTR;
            $$.base_type = $2.type;
            $$.name = $2.name;
            $$.array_size = 0;
            
            // Add to symbol table
            insert_symbol($$.name, $$.type, $$.base_type, 
                         current_table == global_table ? KIND_GLOBAL : KIND_LOCAL, 0);
        }
    ;

direct_declarator
    : IDENTIFIER
        {
            $$.name = $1;
            $$.type = current_type;
            $$.base_type = TYPE_VOID;
            $$.array_size = 0;
            
            // Add to symbol table
            insert_symbol($$.name, $$.type, $$.base_type, 
                         current_table == global_table ? KIND_GLOBAL : KIND_LOCAL, 0);
        }
    | IDENTIFIER '[' INTEGER_CONSTANT ']'
        {
            $$.name = $1;
            $$.type = TYPE_ARRAY;
            $$.base_type = current_type;
            $$.array_size = $3;
            
            // Add to symbol table
            insert_symbol($$.name, $$.type, $$.base_type, 
                         current_table == global_table ? KIND_GLOBAL : KIND_LOCAL, $$.array_size);
        }
    | IDENTIFIER '(' parameter_list ')'
        {
            $$.name = $1;
            $$.type = TYPE_FUNC;
            $$.base_type = current_type; // Return type
            $$.array_size = 0;
            
            // Add to symbol table
            SymbolEntry *entry = insert_symbol($$.name, $$.type, $$.base_type, KIND_FUNCTION, 0);
            
            // Create nested symbol table for function
            entry->nested_table = create_symbol_table($$.name, current_table);
        }
    | IDENTIFIER '(' ')'
        {
            $$.name = $1;
            $$.type = TYPE_FUNC;
            $$.base_type = current_type; // Return type
            $$.array_size = 0;
            
            // Add to symbol table
            SymbolEntry *entry = insert_symbol($$.name, $$.type, $$.base_type, KIND_FUNCTION, 0);
            
            // Create nested symbol table for function
            entry->nested_table = create_symbol_table($$.name, current_table);
        }
    ;

parameter_list
    : parameter_declaration
        {
            // Parameter is handled in parameter_declaration
        }
    | parameter_list ',' parameter_declaration
        {
            // Parameters are handled in parameter_declaration
        }
    ;

parameter_declaration
    : type_specifier declarator
        {
            $$.type = $1;
            $$.name = $2.name;
            
            // Update the parameter's kind in the symbol table
            SymbolEntry *entry = lookup_symbol($2.name, current_table, 0);
            if (entry) {
                entry->kind = KIND_PARAM;
            }
        }
    ;

initializer
    : assignment_expression
        {
            $$ = $1;
        }
    ;

statement
    : compound_statement
        {
            $$ = $1;
        }
    | expression_statement
        {
            $$.code = $1.code;
            $$.next = quad_index;
        }
    | selection_statement
        {
            $$ = $1;
        }
    | iteration_statement
        {
            $$ = $1;
        }
    | jump_statement
        {
            $$ = $1;
        }
    ;

compound_statement
    : BEGIN_BLOCK END_BLOCK
        {
            $$.code = strdup("");
            $$.next = quad_index;
        }
    | BEGIN_BLOCK block_item_list END_BLOCK
        {
            $$ = $2;
        }
    ;

block_item_list
    : block_item
        {
            $$ = $1;
        }
    | block_item_list block_item
        {
            $$.code = concat_code($1.code, $2.code);
            $$.next = $2.next;
        }
    ;

block_item
    : declaration
        {
            $$.code = strdup("");
            $$.next = quad_index;
        }
    | statement
        {
            $$ = $1;
        }
    ;
expression_statement
    : ';'
        {
            $$.place = strdup("");
            $$.code = strdup("");
            $$.type = TYPE_VOID;
        }
    | expression ';'
        {
            $$ = $1;
        }
    ;




selection_statement
    : IF '(' expression ')' statement
        {
            $$.next = quad_index;
            
            int true_label = quad_index;
            int end_label = quad_index + 1;
            
            char *code = (char*)malloc(2000);
            sprintf(code, "%s\nL%d: if %s goto L%d\ngoto L%d\nL%d: %s\nL%d:", 
                    $3.code, 
                    quad_index, $3.place, true_label + 2, 
                    end_label + 2,
                    true_label + 2, $5.code,
                    end_label + 2);
            
            emit("if", $3.place, int_to_str(true_label + 2), NULL);
            emit("goto", int_to_str(end_label + 2), NULL, NULL);
            // The true branch code is already in $5.code
            emit("label", int_to_str(end_label + 2), NULL, NULL);
            
            $$.code = code;
        }
    | IF '(' expression ')' statement ELSE statement
        {
            $$.next = quad_index;
            
            int true_label = quad_index;
            int false_label = quad_index + 1;
            int end_label = quad_index + 2;
            
            char *code = (char*)malloc(3000);
            sprintf(code, "%s\nL%d: if %s goto L%d\ngoto L%d\nL%d: %s\ngoto L%d\nL%d: %s\nL%d:", 
                    $3.code, 
                    quad_index, $3.place, true_label + 3, 
                    false_label + 3,
                    true_label + 3, $5.code,
                    end_label + 3,
                    false_label + 3, $7.code,
                    end_label + 3);
            
            emit("if", $3.place, int_to_str(true_label + 3), NULL);
            emit("goto", int_to_str(false_label + 3), NULL, NULL);
            // The true branch code is already in $5.code
            emit("goto", int_to_str(end_label + 3), NULL, NULL);
            // The false branch code is already in $7.code
            emit("label", int_to_str(end_label + 3), NULL, NULL);
            
            $$.code = code;
        }
    ;

iteration_statement
    : WHILE '(' expression ')' statement
        {
            $$.next = quad_index;
            
            int begin_label = quad_index;
            int true_label = quad_index + 1;
            int end_label = quad_index + 2;
            
            char *code = (char*)malloc(2000);
            sprintf(code, "L%d: %s\nL%d: if %s goto L%d\ngoto L%d\nL%d: %s\ngoto L%d\nL%d:", 
                    begin_label, $3.code, 
                    quad_index, $3.place, true_label + 3, 
                    end_label + 3,
                    true_label + 3, $5.code,
                    begin_label,
                    end_label + 3);
            
            emit("label", int_to_str(begin_label), NULL, NULL);
            emit("if", $3.place, int_to_str(true_label + 3), NULL);
            emit("goto", int_to_str(end_label + 3), NULL, NULL);
            // The loop body code is already in $5.code
            emit("goto", int_to_str(begin_label), NULL, NULL);
            emit("label", int_to_str(end_label + 3), NULL, NULL);
            
            $$.code = code;
        }
    | DO statement WHILE '(' expression ')' ';'
        {
            $$.next = quad_index;
            
            int begin_label = quad_index;
            int end_label = quad_index + 1;
            
            char *code = (char*)malloc(2000);
            sprintf(code, "L%d: %s\n%s\nL%d: if %s goto L%d\nL%d:", 
                    begin_label, $2.code, 
                    $5.code,
                    quad_index, $5.place, begin_label,
                    end_label + 2);
            
            emit("label", int_to_str(begin_label), NULL, NULL);
            // The loop body code is already in $2.code
            emit("if", $5.place, int_to_str(begin_label), NULL);
            emit("label", int_to_str(end_label + 2), NULL, NULL);
            
            $$.code = code;
        }
| FOR '(' expression_statement expression_statement ')' statement
    {
        $$.next = quad_index;
        
        int cond_label = quad_index + 1;
        int body_label = quad_index + 2;
        int end_label = quad_index + 3;
        
        char *code = (char*)malloc(2000);
        sprintf(code, "%s\nL%d: %s\nL%d: if %s goto L%d\ngoto L%d\nL%d: %s\ngoto L%d\nL%d:", 
                $3.code, 
                cond_label, $4.code,
                quad_index, $4.place, body_label + 4, 
                end_label + 4,
                body_label + 4, $6.code,
                cond_label,
                end_label + 4);
        
        emit("label", int_to_str(cond_label), NULL, NULL);
        emit("if", $4.place, int_to_str(body_label + 4), NULL);
        emit("goto", int_to_str(end_label + 4), NULL, NULL);
        // The loop body code is already in $6.code
        emit("goto", int_to_str(cond_label), NULL, NULL);
        emit("label", int_to_str(end_label + 4), NULL, NULL);
        
        $$.code = code;
    }

    | FOR '(' expression_statement expression_statement expression ')' statement
        {
            $$.next = quad_index;
            
            int init_label = quad_index;
            (void)init_label;  // Suppress unused variable warning
            int cond_label = quad_index + 1;
            int body_label = quad_index + 2;
            int update_label = quad_index + 3;
            int end_label = quad_index + 4;
            
            char *code = (char*)malloc(3000);
            sprintf(code, "%s\nL%d: %s\nL%d: if %s goto L%d\ngoto L%d\nL%d: %s\nL%d: %s\ngoto L%d\nL%d:", 
                    $3.code, 
                    cond_label, $4.code,
                    quad_index, $4.place, body_label + 5, 
                    end_label + 5,
                    body_label + 5, $7.code,
                    update_label + 5, $5.code,
                    cond_label,
                    end_label + 5);
            
            emit("label", int_to_str(cond_label), NULL, NULL);
            emit("if", $4.place, int_to_str(body_label + 5), NULL);
            emit("goto", int_to_str(end_label + 5), NULL, NULL);
            // The loop body code is already in $7.code
            emit("label", int_to_str(update_label + 5), NULL, NULL);
            // The update code is already in $5.code
            emit("goto", int_to_str(cond_label), NULL, NULL);
            emit("label", int_to_str(end_label + 5), NULL, NULL);
            
            $$.code = code;
        }
    ;

jump_statement
    : RETURN ';'
        {
            $$.code = strdup("return\n");
            emit("return", NULL, NULL, NULL);
            $$.next = quad_index;
        }
    | RETURN expression ';'
        {
            char *code = (char*)malloc(1000);
            sprintf(code, "%s\nreturn %s\n", $2.code, $2.place);
            emit("return", $2.place, NULL, NULL);
            
            $$.code = code;
            $$.next = quad_index;
        }
    ;

translation_unit
    : external_declaration
        {
            // Initialize global symbol table and quad array
            global_table = create_symbol_table("global", NULL);
            current_table = global_table;
            quad_array = (Quad*)malloc(1000 * sizeof(Quad));
        }
    | translation_unit external_declaration
        {
            // Continue processing external declarations
        }
    ;

external_declaration
    : function_definition
        {
            // Function definition is handled in function_definition
        }
    | declaration
        {
            // Global declaration is handled in declaration
        }
    ;

function_definition
    : type_specifier declarator compound_statement
        {
            // Set current function
            current_function = $2.name;
            
            // Find function entry in symbol table
            SymbolEntry *func_entry = lookup_symbol($2.name, global_table, 0);
            if (func_entry && func_entry->type == TYPE_FUNC) {
                // Switch to function's symbol table
                current_table = func_entry->nested_table;
            } else {
                fprintf(stderr, "Error: Function '%s' not properly declared\n", $2.name);
            }
            
            // Emit function entry
            emit("function", $2.name, NULL, NULL);
            
            // Emit function body
            char *code = $3.code;
            (void)code;  // Suppress unused variable warning
            
            // Switch back to global table
            current_table = global_table;
        }
    ;


%%

void yyerror(const char *s) {
    fprintf(stderr, "Error at line %d: %s\n", line_num, s);
}

int main(int argc, char *argv[]) {
    if (argc != 2) {
        fprintf(stderr, "Usage: %s <input_file>\n", argv[0]);
        return 1;
    }

    FILE *input_file = fopen(argv[1], "r");
    if (!input_file) {
        fprintf(stderr, "Cannot open input file %s\n", argv[1]);
        return 1;
    }

    // Extract roll number and test number from filename
char roll[20];
int test_num = 0;
sscanf(argv[1], "%[^_]_test%d.mc", roll, &test_num);


 // Add these debug printf statements here
    printf("Input file: %s\n", argv[1]);
    printf("Extracted roll: %s, test number: %d\n", roll, test_num);

// Create output filename
char output_filename[100];
sprintf(output_filename, "%s_quads%d.out", roll, test_num);

printf("Output file: %s\n", output_filename);

    FILE *output_file = fopen(output_filename, "w");
if (!output_file) {
    fprintf(stderr, "Error: Cannot open output file %s: %s\n", 
            output_filename, strerror(errno));
    fclose(input_file);
    return 1;
}


    // Set input file as yyin
    yyin = input_file;

    // Initialize global symbol table and quad array
    global_table = create_symbol_table("global", NULL);
    current_table = global_table;
    quad_array = (Quad*)malloc(1000 * sizeof(Quad));

    // Parse the input
    yyparse();

    // Print symbol table and quad array to output file
    print_symbol_table(global_table, output_file);
    fprintf(output_file, "\n");
    print_quad_array(output_file);

    // Close files
    fclose(input_file);
    fclose(output_file);

    return 0;
}
