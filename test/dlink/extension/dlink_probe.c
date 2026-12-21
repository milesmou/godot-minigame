/*
 * Minimal zero-dependency C GDExtension for Godot 4 WebAssembly dynamic-linking
 * verification on mini-game platforms (WeChat / Douyin / TikTok).
 *
 * Registers class `DlinkProbe` (inherits `RefCounted`) with methods:
 *   - ping() -> String            ("dlink-probe-ok")
 *   - add(a: int, b: int) -> int  (a + b)
 *   - bump_counter() -> int       (increments per-instance & global counters)
 *   - get_global_hits() -> int    (returns total bump_counter calls across instances)
 */

#include <stddef.h>
#include <stdint.h>
#include <string.h>

#if defined(__EMSCRIPTEN__) || defined(__GNUC__) || defined(__clang__)
#define DLINK_EXPORT __attribute__((visibility("default")))
#else
#define DLINK_EXPORT
#endif

typedef uint8_t GDExtensionBool;
typedef int64_t GDExtensionInt;
typedef void *GDExtensionVariantPtr;
typedef const void *GDExtensionConstVariantPtr;
typedef void *GDExtensionUninitializedVariantPtr;
typedef void *GDExtensionStringNamePtr;
typedef const void *GDExtensionConstStringNamePtr;
typedef void *GDExtensionUninitializedStringNamePtr;
typedef void *GDExtensionStringPtr;
typedef const void *GDExtensionConstStringPtr;
typedef void *GDExtensionUninitializedStringPtr;
typedef void *GDExtensionObjectPtr;
typedef void *GDExtensionTypePtr;
typedef const void *GDExtensionConstTypePtr;
typedef void *GDExtensionUninitializedTypePtr;
typedef void *GDExtensionClassInstancePtr;
typedef void *GDExtensionClassLibraryPtr;

typedef enum {
	GDEXTENSION_VARIANT_TYPE_NIL = 0,
	GDEXTENSION_VARIANT_TYPE_BOOL = 1,
	GDEXTENSION_VARIANT_TYPE_INT = 2,
	GDEXTENSION_VARIANT_TYPE_FLOAT = 3,
	GDEXTENSION_VARIANT_TYPE_STRING = 4,
	GDEXTENSION_VARIANT_TYPE_STRING_NAME = 21,
} GDExtensionVariantType;

typedef enum {
	GDEXTENSION_CALL_OK = 0,
	GDEXTENSION_CALL_ERROR_INVALID_METHOD = 1,
	GDEXTENSION_CALL_ERROR_INVALID_ARGUMENT = 2,
	GDEXTENSION_CALL_ERROR_TOO_MANY_ARGUMENTS = 3,
	GDEXTENSION_CALL_ERROR_TOO_FEW_ARGUMENTS = 4,
	GDEXTENSION_CALL_ERROR_INSTANCE_IS_NULL = 5,
} GDExtensionCallErrorType;

typedef struct {
	GDExtensionCallErrorType error;
	int32_t argument;
	int32_t expected;
} GDExtensionCallError;

typedef enum {
	GDEXTENSION_INITIALIZATION_CORE = 0,
	GDEXTENSION_INITIALIZATION_SERVERS = 1,
	GDEXTENSION_INITIALIZATION_SCENE = 2,
	GDEXTENSION_INITIALIZATION_EDITOR = 3,
} GDExtensionInitializationLevel;

typedef enum {
	GDEXTENSION_METHOD_FLAG_NORMAL = 1,
	GDEXTENSION_METHOD_FLAG_CONST = 4,
	GDEXTENSION_METHOD_FLAGS_DEFAULT = 1,
} GDExtensionClassMethodFlags;

typedef enum {
	GDEXTENSION_METHOD_ARGUMENT_METADATA_NONE = 0,
	GDEXTENSION_METHOD_ARGUMENT_METADATA_INT_IS_INT64 = 4,
} GDExtensionClassMethodArgumentMetadata;

typedef void (*GDExtensionInterfaceFunctionPtr)(void);
typedef GDExtensionInterfaceFunctionPtr (*GDExtensionInterfaceGetProcAddress)(const char *p_function_name);
typedef void (*GDExtensionInitializeCallback)(void *userdata, GDExtensionInitializationLevel p_level);
typedef void (*GDExtensionDeinitializeCallback)(void *userdata, GDExtensionInitializationLevel p_level);

typedef struct {
	GDExtensionInitializationLevel minimum_initialization_level;
	void *userdata;
	GDExtensionInitializeCallback initialize;
	GDExtensionDeinitializeCallback deinitialize;
} GDExtensionInitialization;

typedef struct {
	GDExtensionVariantType type;
	GDExtensionStringNamePtr name;
	GDExtensionStringNamePtr class_name;
	uint32_t hint;
	GDExtensionStringPtr hint_string;
	uint32_t usage;
} GDExtensionPropertyInfo;

typedef void (*GDExtensionVariantFromTypeConstructorFunc)(GDExtensionUninitializedVariantPtr, GDExtensionTypePtr);
typedef void (*GDExtensionTypeFromVariantConstructorFunc)(GDExtensionUninitializedTypePtr, GDExtensionVariantPtr);
typedef void (*GDExtensionPtrDestructor)(GDExtensionTypePtr p_base);

typedef GDExtensionObjectPtr (*GDExtensionClassCreateInstance2)(void *p_class_userdata, GDExtensionBool p_notify_postinitialize);
typedef void (*GDExtensionClassFreeInstance)(void *p_class_userdata, GDExtensionClassInstancePtr p_instance);

typedef struct {
	GDExtensionBool is_virtual;
	GDExtensionBool is_abstract;
	GDExtensionBool is_exposed;
	GDExtensionBool is_runtime;
	GDExtensionConstStringPtr icon_path;
	void *set_func;
	void *get_func;
	void *get_property_list_func;
	void *free_property_list_func;
	void *property_can_revert_func;
	void *property_get_revert_func;
	void *validate_property_func;
	void *notification_func;
	void *to_string_func;
	void *reference_func;
	void *unreference_func;
	GDExtensionClassCreateInstance2 create_instance_func;
	GDExtensionClassFreeInstance free_instance_func;
	void *recreate_instance_func;
	void *get_virtual_func;
	void *get_virtual_call_data_func;
	void *call_virtual_with_data_func;
	void *class_userdata;
} GDExtensionClassCreationInfo4;

typedef void (*GDExtensionClassMethodCall)(
	void *method_userdata,
	GDExtensionClassInstancePtr p_instance,
	const GDExtensionConstVariantPtr *p_args,
	GDExtensionInt p_argument_count,
	GDExtensionVariantPtr r_return,
	GDExtensionCallError *r_error
);

typedef void (*GDExtensionClassMethodPtrCall)(
	void *method_userdata,
	GDExtensionClassInstancePtr p_instance,
	const GDExtensionConstTypePtr *p_args,
	GDExtensionTypePtr r_ret
);

typedef struct {
	GDExtensionStringNamePtr name;
	void *method_userdata;
	GDExtensionClassMethodCall call_func;
	GDExtensionClassMethodPtrCall ptrcall_func;
	uint32_t method_flags;
	GDExtensionBool has_return_value;
	GDExtensionPropertyInfo *return_value_info;
	GDExtensionClassMethodArgumentMetadata return_value_metadata;
	uint32_t argument_count;
	GDExtensionPropertyInfo *arguments_info;
	GDExtensionClassMethodArgumentMetadata *arguments_metadata;
	uint32_t default_argument_count;
	GDExtensionVariantPtr *default_arguments;
} GDExtensionClassMethodInfo;

typedef void (*GDExtensionInterfaceStringNameNewWithUtf8Chars)(GDExtensionUninitializedStringNamePtr r_dest, const char *p_contents);
typedef void (*GDExtensionInterfaceStringNewWithUtf8Chars)(GDExtensionUninitializedStringPtr r_dest, const char *p_contents);
typedef void *(*GDExtensionInterfaceMemAlloc)(size_t p_bytes);
typedef void (*GDExtensionInterfaceMemFree)(void *p_ptr);
typedef GDExtensionObjectPtr (*GDExtensionInterfaceClassdbConstructObject2)(GDExtensionConstStringNamePtr p_classname);
typedef void (*GDExtensionInterfaceObjectSetInstance)(GDExtensionObjectPtr p_o, GDExtensionConstStringNamePtr p_classname, GDExtensionClassInstancePtr p_instance);
typedef void (*GDExtensionInterfaceClassdbRegisterExtensionClass4)(
	GDExtensionClassLibraryPtr p_library,
	GDExtensionConstStringNamePtr p_class_name,
	GDExtensionConstStringNamePtr p_parent_class_name,
	const GDExtensionClassCreationInfo4 *p_extension_funcs
);
typedef void (*GDExtensionInterfaceClassdbUnregisterExtensionClass)(
	GDExtensionClassLibraryPtr p_library,
	GDExtensionConstStringNamePtr p_class_name
);
typedef void (*GDExtensionInterfaceClassdbRegisterExtensionClassMethod)(
	GDExtensionClassLibraryPtr p_library,
	GDExtensionConstStringNamePtr p_class_name,
	const GDExtensionClassMethodInfo *p_method_info
);
typedef GDExtensionVariantFromTypeConstructorFunc (*GDExtensionInterfaceGetVariantFromTypeConstructor)(GDExtensionVariantType p_type);
typedef GDExtensionTypeFromVariantConstructorFunc (*GDExtensionInterfaceGetVariantToTypeConstructor)(GDExtensionVariantType p_type);
typedef GDExtensionPtrDestructor (*GDExtensionInterfaceVariantGetPtrDestructor)(GDExtensionVariantType p_type);
typedef GDExtensionVariantType (*GDExtensionInterfaceVariantGetType)(GDExtensionConstVariantPtr p_self);

/* Opaque storage matching Godot String / StringName ABI (one pointer wide). */
typedef struct {
	void *opaque;
} GdOpaquePtr;

typedef struct {
	int64_t counter;
} DlinkProbeInstance;

static GDExtensionClassLibraryPtr g_library = NULL;
static GDExtensionInterfaceStringNameNewWithUtf8Chars g_string_name_new = NULL;
static GDExtensionInterfaceStringNewWithUtf8Chars g_string_new = NULL;
static GDExtensionInterfaceMemAlloc g_mem_alloc = NULL;
static GDExtensionInterfaceMemFree g_mem_free = NULL;
static GDExtensionInterfaceClassdbConstructObject2 g_construct_object2 = NULL;
static GDExtensionInterfaceObjectSetInstance g_object_set_instance = NULL;
static GDExtensionInterfaceClassdbRegisterExtensionClass4 g_register_class4 = NULL;
static GDExtensionInterfaceClassdbUnregisterExtensionClass g_unregister_class = NULL;
static GDExtensionInterfaceClassdbRegisterExtensionClassMethod g_register_method = NULL;
static GDExtensionVariantFromTypeConstructorFunc g_variant_from_int = NULL;
static GDExtensionVariantFromTypeConstructorFunc g_variant_from_string = NULL;
static GDExtensionTypeFromVariantConstructorFunc g_int_from_variant = NULL;
static GDExtensionPtrDestructor g_string_destroy = NULL;
static GDExtensionPtrDestructor g_string_name_destroy = NULL;
static GDExtensionInterfaceVariantGetType g_variant_get_type = NULL;

static int64_t g_global_hits = 0;

static void make_string_name(GdOpaquePtr *out, const char *text) {
	out->opaque = NULL;
	g_string_name_new(out, text);
}

static void destroy_string_name(GdOpaquePtr *name) {
	if (g_string_name_destroy && name->opaque) {
		g_string_name_destroy(name);
	}
	name->opaque = NULL;
}

static void make_string(GdOpaquePtr *out, const char *text) {
	out->opaque = NULL;
	g_string_new(out, text);
}

static void destroy_string(GdOpaquePtr *str) {
	if (g_string_destroy && str->opaque) {
		g_string_destroy(str);
	}
	str->opaque = NULL;
}

static GDExtensionObjectPtr dlink_probe_create(void *p_userdata, GDExtensionBool p_notify_postinitialize) {
	(void)p_userdata;
	(void)p_notify_postinitialize;
	GdOpaquePtr parent_name;
	GdOpaquePtr class_name;
	make_string_name(&parent_name, "RefCounted");
	make_string_name(&class_name, "DlinkProbe");

	GDExtensionObjectPtr obj = g_construct_object2(&parent_name);
	DlinkProbeInstance *inst = (DlinkProbeInstance *)g_mem_alloc(sizeof(DlinkProbeInstance));
	if (inst) {
		inst->counter = 0;
	}
	g_object_set_instance(obj, &class_name, inst);

	destroy_string_name(&class_name);
	destroy_string_name(&parent_name);
	return obj;
}

static void dlink_probe_free(void *p_userdata, GDExtensionClassInstancePtr p_instance) {
	(void)p_userdata;
	if (p_instance) {
		g_mem_free(p_instance);
	}
}

static void dlink_probe_ping_call(
	void *method_userdata,
	GDExtensionClassInstancePtr p_instance,
	const GDExtensionConstVariantPtr *p_args,
	GDExtensionInt p_argument_count,
	GDExtensionVariantPtr r_return,
	GDExtensionCallError *r_error
) {
	(void)method_userdata;
	(void)p_args;
	if (!p_instance) {
		r_error->error = GDEXTENSION_CALL_ERROR_INSTANCE_IS_NULL;
		return;
	}
	if (p_argument_count != 0) {
		r_error->error = GDEXTENSION_CALL_ERROR_TOO_MANY_ARGUMENTS;
		r_error->expected = 0;
		return;
	}
	GdOpaquePtr text;
	make_string(&text, "dlink-probe-ok");
	g_variant_from_string(r_return, &text);
	destroy_string(&text);
	r_error->error = GDEXTENSION_CALL_OK;
}

static void dlink_probe_ping_ptrcall(
	void *method_userdata,
	GDExtensionClassInstancePtr p_instance,
	const GDExtensionConstTypePtr *p_args,
	GDExtensionTypePtr r_ret
) {
	(void)method_userdata;
	(void)p_instance;
	(void)p_args;
	g_string_new(r_ret, "dlink-probe-ok");
}

static void dlink_probe_add_call(
	void *method_userdata,
	GDExtensionClassInstancePtr p_instance,
	const GDExtensionConstVariantPtr *p_args,
	GDExtensionInt p_argument_count,
	GDExtensionVariantPtr r_return,
	GDExtensionCallError *r_error
) {
	(void)method_userdata;
	if (!p_instance) {
		r_error->error = GDEXTENSION_CALL_ERROR_INSTANCE_IS_NULL;
		return;
	}
	if (p_argument_count < 2) {
		r_error->error = GDEXTENSION_CALL_ERROR_TOO_FEW_ARGUMENTS;
		r_error->expected = 2;
		return;
	}
	if (p_argument_count > 2) {
		r_error->error = GDEXTENSION_CALL_ERROR_TOO_MANY_ARGUMENTS;
		r_error->expected = 2;
		return;
	}
	if (g_variant_get_type(p_args[0]) != GDEXTENSION_VARIANT_TYPE_INT) {
		r_error->error = GDEXTENSION_CALL_ERROR_INVALID_ARGUMENT;
		r_error->argument = 0;
		r_error->expected = GDEXTENSION_VARIANT_TYPE_INT;
		return;
	}
	if (g_variant_get_type(p_args[1]) != GDEXTENSION_VARIANT_TYPE_INT) {
		r_error->error = GDEXTENSION_CALL_ERROR_INVALID_ARGUMENT;
		r_error->argument = 1;
		r_error->expected = GDEXTENSION_VARIANT_TYPE_INT;
		return;
	}
	int64_t a = 0;
	int64_t b = 0;
	g_int_from_variant(&a, (GDExtensionVariantPtr)p_args[0]);
	g_int_from_variant(&b, (GDExtensionVariantPtr)p_args[1]);
	int64_t sum = a + b;
	g_variant_from_int(r_return, &sum);
	r_error->error = GDEXTENSION_CALL_OK;
}

static void dlink_probe_add_ptrcall(
	void *method_userdata,
	GDExtensionClassInstancePtr p_instance,
	const GDExtensionConstTypePtr *p_args,
	GDExtensionTypePtr r_ret
) {
	(void)method_userdata;
	(void)p_instance;
	int64_t a = *(const int64_t *)p_args[0];
	int64_t b = *(const int64_t *)p_args[1];
	*(int64_t *)r_ret = a + b;
}

static void dlink_probe_bump_call(
	void *method_userdata,
	GDExtensionClassInstancePtr p_instance,
	const GDExtensionConstVariantPtr *p_args,
	GDExtensionInt p_argument_count,
	GDExtensionVariantPtr r_return,
	GDExtensionCallError *r_error
) {
	(void)method_userdata;
	(void)p_args;
	if (!p_instance) {
		r_error->error = GDEXTENSION_CALL_ERROR_INSTANCE_IS_NULL;
		return;
	}
	if (p_argument_count != 0) {
		r_error->error = GDEXTENSION_CALL_ERROR_TOO_MANY_ARGUMENTS;
		r_error->expected = 0;
		return;
	}
	DlinkProbeInstance *inst = (DlinkProbeInstance *)p_instance;
	inst->counter += 1;
	g_global_hits += 1;
	int64_t value = inst->counter;
	g_variant_from_int(r_return, &value);
	r_error->error = GDEXTENSION_CALL_OK;
}

static void dlink_probe_bump_ptrcall(
	void *method_userdata,
	GDExtensionClassInstancePtr p_instance,
	const GDExtensionConstTypePtr *p_args,
	GDExtensionTypePtr r_ret
) {
	(void)method_userdata;
	(void)p_args;
	DlinkProbeInstance *inst = (DlinkProbeInstance *)p_instance;
	inst->counter += 1;
	g_global_hits += 1;
	*(int64_t *)r_ret = inst->counter;
}

static void dlink_probe_global_hits_call(
	void *method_userdata,
	GDExtensionClassInstancePtr p_instance,
	const GDExtensionConstVariantPtr *p_args,
	GDExtensionInt p_argument_count,
	GDExtensionVariantPtr r_return,
	GDExtensionCallError *r_error
) {
	(void)method_userdata;
	(void)p_args;
	if (!p_instance) {
		r_error->error = GDEXTENSION_CALL_ERROR_INSTANCE_IS_NULL;
		return;
	}
	if (p_argument_count != 0) {
		r_error->error = GDEXTENSION_CALL_ERROR_TOO_MANY_ARGUMENTS;
		r_error->expected = 0;
		return;
	}
	int64_t value = g_global_hits;
	g_variant_from_int(r_return, &value);
	r_error->error = GDEXTENSION_CALL_OK;
}

static void dlink_probe_global_hits_ptrcall(
	void *method_userdata,
	GDExtensionClassInstancePtr p_instance,
	const GDExtensionConstTypePtr *p_args,
	GDExtensionTypePtr r_ret
) {
	(void)method_userdata;
	(void)p_instance;
	(void)p_args;
	*(int64_t *)r_ret = g_global_hits;
}

static void register_method_0(
	GdOpaquePtr *class_name,
	const char *method_name,
	GDExtensionVariantType ret_type,
	GDExtensionClassMethodArgumentMetadata ret_meta,
	GDExtensionClassMethodCall call_func,
	GDExtensionClassMethodPtrCall ptrcall_func,
	uint32_t flags
) {
	GdOpaquePtr name;
	GdOpaquePtr empty_sn;
	GdOpaquePtr empty_str;
	make_string_name(&name, method_name);
	make_string_name(&empty_sn, "");
	make_string(&empty_str, "");

	GDExtensionPropertyInfo ret_info;
	memset(&ret_info, 0, sizeof(ret_info));
	ret_info.type = ret_type;
	ret_info.name = &empty_sn;
	ret_info.class_name = &empty_sn;
	ret_info.hint = 0;
	ret_info.hint_string = &empty_str;
	ret_info.usage = 6; /* PROPERTY_USAGE_DEFAULT */

	GDExtensionClassMethodInfo info;
	memset(&info, 0, sizeof(info));
	info.name = &name;
	info.call_func = call_func;
	info.ptrcall_func = ptrcall_func;
	info.method_flags = flags;
	info.has_return_value = 1;
	info.return_value_info = &ret_info;
	info.return_value_metadata = ret_meta;

	g_register_method(g_library, class_name, &info);

	destroy_string(&empty_str);
	destroy_string_name(&empty_sn);
	destroy_string_name(&name);
}

static void register_add_method(GdOpaquePtr *class_name) {
	GdOpaquePtr name;
	GdOpaquePtr empty_sn;
	GdOpaquePtr arg_a;
	GdOpaquePtr arg_b;
	GdOpaquePtr empty_str;
	make_string_name(&name, "add");
	make_string_name(&empty_sn, "");
	make_string_name(&arg_a, "a");
	make_string_name(&arg_b, "b");
	make_string(&empty_str, "");

	GDExtensionPropertyInfo ret_info;
	memset(&ret_info, 0, sizeof(ret_info));
	ret_info.type = GDEXTENSION_VARIANT_TYPE_INT;
	ret_info.name = &empty_sn;
	ret_info.class_name = &empty_sn;
	ret_info.hint_string = &empty_str;
	ret_info.usage = 6;

	GDExtensionPropertyInfo args_info[2];
	memset(args_info, 0, sizeof(args_info));
	args_info[0].type = GDEXTENSION_VARIANT_TYPE_INT;
	args_info[0].name = &arg_a;
	args_info[0].class_name = &empty_sn;
	args_info[0].hint_string = &empty_str;
	args_info[0].usage = 6;
	args_info[1].type = GDEXTENSION_VARIANT_TYPE_INT;
	args_info[1].name = &arg_b;
	args_info[1].class_name = &empty_sn;
	args_info[1].hint_string = &empty_str;
	args_info[1].usage = 6;

	GDExtensionClassMethodArgumentMetadata args_meta[2] = {
		GDEXTENSION_METHOD_ARGUMENT_METADATA_INT_IS_INT64,
		GDEXTENSION_METHOD_ARGUMENT_METADATA_INT_IS_INT64,
	};

	GDExtensionClassMethodInfo info;
	memset(&info, 0, sizeof(info));
	info.name = &name;
	info.call_func = dlink_probe_add_call;
	info.ptrcall_func = dlink_probe_add_ptrcall;
	info.method_flags = GDEXTENSION_METHOD_FLAG_NORMAL | GDEXTENSION_METHOD_FLAG_CONST;
	info.has_return_value = 1;
	info.return_value_info = &ret_info;
	info.return_value_metadata = GDEXTENSION_METHOD_ARGUMENT_METADATA_INT_IS_INT64;
	info.argument_count = 2;
	info.arguments_info = args_info;
	info.arguments_metadata = args_meta;

	g_register_method(g_library, class_name, &info);

	destroy_string(&empty_str);
	destroy_string_name(&arg_b);
	destroy_string_name(&arg_a);
	destroy_string_name(&empty_sn);
	destroy_string_name(&name);
}

static void initialize_dlink_probe(void *userdata, GDExtensionInitializationLevel p_level) {
	(void)userdata;
	if (p_level != GDEXTENSION_INITIALIZATION_SCENE) {
		return;
	}
	GdOpaquePtr class_name;
	GdOpaquePtr parent_name;
	make_string_name(&class_name, "DlinkProbe");
	make_string_name(&parent_name, "RefCounted");

	GDExtensionClassCreationInfo4 info;
	memset(&info, 0, sizeof(info));
	info.is_exposed = 1;
	info.create_instance_func = dlink_probe_create;
	info.free_instance_func = dlink_probe_free;

	g_register_class4(g_library, &class_name, &parent_name, &info);

	register_method_0(
		&class_name,
		"ping",
		GDEXTENSION_VARIANT_TYPE_STRING,
		GDEXTENSION_METHOD_ARGUMENT_METADATA_NONE,
		dlink_probe_ping_call,
		dlink_probe_ping_ptrcall,
		GDEXTENSION_METHOD_FLAG_NORMAL | GDEXTENSION_METHOD_FLAG_CONST
	);
	register_add_method(&class_name);
	register_method_0(
		&class_name,
		"bump_counter",
		GDEXTENSION_VARIANT_TYPE_INT,
		GDEXTENSION_METHOD_ARGUMENT_METADATA_INT_IS_INT64,
		dlink_probe_bump_call,
		dlink_probe_bump_ptrcall,
		GDEXTENSION_METHOD_FLAG_NORMAL
	);
	register_method_0(
		&class_name,
		"get_global_hits",
		GDEXTENSION_VARIANT_TYPE_INT,
		GDEXTENSION_METHOD_ARGUMENT_METADATA_INT_IS_INT64,
		dlink_probe_global_hits_call,
		dlink_probe_global_hits_ptrcall,
		GDEXTENSION_METHOD_FLAG_NORMAL | GDEXTENSION_METHOD_FLAG_CONST
	);

	destroy_string_name(&parent_name);
	destroy_string_name(&class_name);
}

static void deinitialize_dlink_probe(void *userdata, GDExtensionInitializationLevel p_level) {
	(void)userdata;
	if (p_level != GDEXTENSION_INITIALIZATION_SCENE) {
		return;
	}
	GdOpaquePtr class_name;
	make_string_name(&class_name, "DlinkProbe");
	g_unregister_class(g_library, &class_name);
	destroy_string_name(&class_name);
}

DLINK_EXPORT GDExtensionBool dlink_probe_library_init(
	GDExtensionInterfaceGetProcAddress p_get_proc_address,
	GDExtensionClassLibraryPtr p_library,
	GDExtensionInitialization *r_initialization
) {
	if (!p_get_proc_address || !p_library || !r_initialization) {
		return 0;
	}
	g_library = p_library;
	g_string_name_new = (GDExtensionInterfaceStringNameNewWithUtf8Chars)p_get_proc_address("string_name_new_with_utf8_chars");
	g_string_new = (GDExtensionInterfaceStringNewWithUtf8Chars)p_get_proc_address("string_new_with_utf8_chars");
	g_mem_alloc = (GDExtensionInterfaceMemAlloc)p_get_proc_address("mem_alloc");
	g_mem_free = (GDExtensionInterfaceMemFree)p_get_proc_address("mem_free");
	g_construct_object2 = (GDExtensionInterfaceClassdbConstructObject2)p_get_proc_address("classdb_construct_object2");
	g_object_set_instance = (GDExtensionInterfaceObjectSetInstance)p_get_proc_address("object_set_instance");
	g_register_class4 = (GDExtensionInterfaceClassdbRegisterExtensionClass4)p_get_proc_address("classdb_register_extension_class4");
	g_unregister_class = (GDExtensionInterfaceClassdbUnregisterExtensionClass)p_get_proc_address("classdb_unregister_extension_class");
	g_register_method = (GDExtensionInterfaceClassdbRegisterExtensionClassMethod)p_get_proc_address("classdb_register_extension_class_method");
	GDExtensionInterfaceGetVariantFromTypeConstructor get_from_type =
		(GDExtensionInterfaceGetVariantFromTypeConstructor)p_get_proc_address("get_variant_from_type_constructor");
	GDExtensionInterfaceGetVariantToTypeConstructor get_to_type =
		(GDExtensionInterfaceGetVariantToTypeConstructor)p_get_proc_address("get_variant_to_type_constructor");
	GDExtensionInterfaceVariantGetPtrDestructor get_destructor =
		(GDExtensionInterfaceVariantGetPtrDestructor)p_get_proc_address("variant_get_ptr_destructor");
	g_variant_get_type = (GDExtensionInterfaceVariantGetType)p_get_proc_address("variant_get_type");

	if (!g_string_name_new || !g_string_new || !g_mem_alloc || !g_mem_free
		|| !g_construct_object2 || !g_object_set_instance || !g_register_class4
		|| !g_unregister_class || !g_register_method || !get_from_type
		|| !get_to_type || !get_destructor || !g_variant_get_type) {
		return 0;
	}

	g_variant_from_int = get_from_type(GDEXTENSION_VARIANT_TYPE_INT);
	g_variant_from_string = get_from_type(GDEXTENSION_VARIANT_TYPE_STRING);
	g_int_from_variant = get_to_type(GDEXTENSION_VARIANT_TYPE_INT);
	g_string_destroy = get_destructor(GDEXTENSION_VARIANT_TYPE_STRING);
	g_string_name_destroy = get_destructor(GDEXTENSION_VARIANT_TYPE_STRING_NAME);

	if (!g_variant_from_int || !g_variant_from_string || !g_int_from_variant) {
		return 0;
	}

	r_initialization->minimum_initialization_level = GDEXTENSION_INITIALIZATION_SCENE;
	r_initialization->userdata = NULL;
	r_initialization->initialize = initialize_dlink_probe;
	r_initialization->deinitialize = deinitialize_dlink_probe;
	return 1;
}
