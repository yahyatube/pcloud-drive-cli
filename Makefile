UNAME_S := $(shell uname -s)

ifeq ($(UNAME_S),Darwin)
    CC  := clang
    CXX := clang++
else
    CC  := gcc
    CXX := g++
endif
AR := ar

DIST_CFLAGS   := $(CFLAGS)
DIST_CXXFLAGS := $(CXXFLAGS)

ifeq ($(UNAME_S),Darwin)
    # Detect Homebrew prefix (Apple Silicon /opt/homebrew vs Intel /usr/local)
    HOMEBREW_PREFIX := $(shell brew --prefix 2>/dev/null || (test -d /opt/homebrew && echo /opt/homebrew || echo /usr/local))

    # Build PKG_CONFIG_PATH for Homebrew libraries (mbedtls@3 / mbedtls, readline, sqlite, fuse)
    EXTRA_PKG_PATHS := $(HOMEBREW_PREFIX)/opt/mbedtls@3/lib/pkgconfig:$(HOMEBREW_PREFIX)/opt/mbedtls/lib/pkgconfig:$(HOMEBREW_PREFIX)/opt/readline/lib/pkgconfig:$(HOMEBREW_PREFIX)/opt/sqlite/lib/pkgconfig:$(HOMEBREW_PREFIX)/lib/pkgconfig:/usr/local/lib/pkgconfig
    export PKG_CONFIG_PATH := $(EXTRA_PKG_PATHS)$(if $(PKG_CONFIG_PATH),:$(PKG_CONFIG_PATH),)

    # Detect macFUSE or FUSE-T (both expose FUSE 2 API)
    FUSE_BACKEND := $(shell ./detect_fuse.sh)
    ifeq ($(FUSE_BACKEND),MACFUSE)
        FUSE_CFLAGS := $(shell pkg-config --cflags fuse 2>/dev/null || echo "-I/usr/local/include/fuse -D_FILE_OFFSET_BITS=64")
        FUSE_LIBS   := $(shell pkg-config --libs fuse 2>/dev/null || echo "-L/usr/local/lib -lfuse")
        FUSE_USE_VERSION := 26
    else ifeq ($(FUSE_BACKEND),FUSET)
        FUSE_CFLAGS := $(shell pkg-config --cflags fuse-t 2>/dev/null || echo "-I/usr/local/include/fuse-t -I$(HOMEBREW_PREFIX)/include/fuse-t -D_FILE_OFFSET_BITS=64")
        FUSE_LIBS   := $(shell pkg-config --libs fuse-t 2>/dev/null || echo "-L/usr/local/lib -L$(HOMEBREW_PREFIX)/lib -lfuse-t")
        FUSE_USE_VERSION := 26
    else
        $(error No macOS FUSE backend found. Install macFUSE (brew install --cask macfuse) or FUSE-T (brew install macos-fuse-t/homebrew-cask/fuse-t))
    endif

    # Detect mbedTLS 3.x from Homebrew
    MBEDTLS_PREFIX := $(shell test -d $(HOMEBREW_PREFIX)/opt/mbedtls@3 && echo $(HOMEBREW_PREFIX)/opt/mbedtls@3 || echo $(HOMEBREW_PREFIX)/opt/mbedtls)
    MBEDTLS_CFLAGS := -I$(MBEDTLS_PREFIX)/include
    MBEDTLS_LIBS   := -L$(MBEDTLS_PREFIX)/lib -lmbedtls -lmbedx509 -lmbedcrypto

    # Detect Homebrew GNU readline (preferred over Apple libedit)
    READLINE_PREFIX := $(shell test -d $(HOMEBREW_PREFIX)/opt/readline && echo $(HOMEBREW_PREFIX)/opt/readline || echo "")
    ifneq ($(READLINE_PREFIX),)
        READLINE_CFLAGS := -I$(READLINE_PREFIX)/include
        READLINE_LIBS   := -L$(READLINE_PREFIX)/lib -lreadline
    else
        READLINE_CFLAGS :=
        READLINE_LIBS   := -lreadline
    endif

    # SQLite & zlib (Homebrew or macOS SDK)
    SQLITE_PREFIX := $(shell test -d $(HOMEBREW_PREFIX)/opt/sqlite && echo $(HOMEBREW_PREFIX)/opt/sqlite || echo "")
    ifneq ($(SQLITE_PREFIX),)
        SQLITE_CFLAGS := -I$(SQLITE_PREFIX)/include
        SQLITE_LIBS   := -L$(SQLITE_PREFIX)/lib -lsqlite3
    else
        SQLITE_CFLAGS :=
        SQLITE_LIBS   := -lsqlite3
    endif

    COMMONFLAGS := -fsanitize=address
    CFLAGS      = -fPIC $(COMMONFLAGS) -I. -I./pclsync $(FUSE_CFLAGS) $(MBEDTLS_CFLAGS) $(READLINE_CFLAGS) $(SQLITE_CFLAGS) -D_DARWIN_USE_64_BIT_INODE
    CXXFLAGS    = $(CFLAGS) -std=c++11
    LIBLDFLAGS  = $(COMMONFLAGS) $(READLINE_LIBS) -lpthread $(SQLITE_LIBS) -lz $(MBEDTLS_LIBS) -framework CoreServices -framework CoreFoundation
    EXECLDFLAGS = $(COMMONFLAGS) $(FUSE_LIBS)
    HARDEN_CFLAGS  := -fstack-protector-strong -D_FORTIFY_SOURCE=2
    HARDEN_LDFLAGS := -Wl,-dead_strip
    LIBOUT := libpcloudcc_lib.dylib
else
    # Linux fallback (allows FUSE2 verification on Linux hosts)
    ifneq ($(wildcard /usr/lib/mbedtls3/pkgconfig/mbedtls.pc),)
        export PKG_CONFIG_PATH := /usr/lib/mbedtls3/pkgconfig$(if $(PKG_CONFIG_PATH),:$(PKG_CONFIG_PATH),)
    endif
    ifdef FORCE_FUSE
        ifeq ($(FORCE_FUSE),2)
            FUSE_VERSION := FUSE2
        else ifeq ($(FORCE_FUSE),3)
            FUSE_VERSION := FUSE3
        else
            $(error FORCE_FUSE must be 2 or 3)
        endif
    else
        FUSE_VERSION := $(shell ./detect_fuse.sh)
    endif
    ifeq ($(FUSE_VERSION),FUSE3)
        FUSE_CFLAGS := $(shell pkg-config --cflags fuse3 2>/dev/null || echo "-I/usr/include/fuse3 -D_FILE_OFFSET_BITS=64")
        FUSE_LIBS := -lfuse3
        FUSE_USE_VERSION := 30
    else ifeq ($(FUSE_VERSION),FUSE2)
        FUSE_CFLAGS := $(shell pkg-config --cflags fuse 2>/dev/null || echo "-I/usr/include/fuse -D_FILE_OFFSET_BITS=64")
        FUSE_LIBS := -lfuse
        FUSE_USE_VERSION := 26
    else
        $(error FUSE library not found)
    endif
    COMMONFLAGS := -fsanitize=address
    MBEDTLS_LINUX_CFLAGS := $(shell MBEDTLS_PKG=$$(pkg-config --list-all 2>/dev/null | grep -E '^mbedtls[^[:space:]]*' | awk '{print $$1}' | head -1); pkg-config --cflags $${MBEDTLS_PKG:-mbedtls} 2>/dev/null || echo "-I/usr/local/include")
    MBEDTLS_LINUX_LIBS   := $(shell MBEDTLS_PKG=$$(pkg-config --list-all 2>/dev/null | grep -E '^mbedtls[^[:space:]]*' | awk '{print $$1}' | head -1); if [ -n "$$MBEDTLS_PKG" ]; then pkg-config --libs $$MBEDTLS_PKG $$(echo $$MBEDTLS_PKG | sed 's/mbedtls/mbedx509/') $$(echo $$MBEDTLS_PKG | sed 's/mbedtls/mbedcrypto/') 2>/dev/null; else pkg-config --libs mbedtls mbedx509 mbedcrypto 2>/dev/null || echo "-L/usr/local/lib -lmbedtls -lmbedx509 -lmbedcrypto"; fi)
    CFLAGS      = -fPIC $(COMMONFLAGS) -I. -I./pclsync -I/usr/include $(FUSE_CFLAGS) $(MBEDTLS_LINUX_CFLAGS)
    CXXFLAGS    = $(CFLAGS) -std=c++11
    LIBLDFLAGS  = $(COMMONFLAGS) -lreadline -lpthread -ludev -lsqlite3 -lz $(MBEDTLS_LINUX_LIBS)
    EXECLDFLAGS = $(COMMONFLAGS) $(FUSE_LIBS)
    HARDEN_CFLAGS  := -fstack-protector-strong -D_FORTIFY_SOURCE=2 -fPIE
    HARDEN_LDFLAGS := -pie -Wl,-z,relro,-z,now
    LIBOUT := libpcloudcc_lib.so
endif

SCAN		:= 0
SRCDIR 		:= .
LIBDIR		:= pclsync

CSRC		:= $(wildcard $(LIBDIR)/*.c)
COBJ		:= $(notdir $(CSRC:%.c=%.o))
CPPSRC		:= $(wildcard $(SRCDIR)/*.cpp)
CPPOBJ		:= $(notdir $(CPPSRC:%.cpp=%.o))

DESTDIR		:= /usr/local
STATIC		:= 1
BUILD		:= release
SSLDBGLVL	:= 0

EXECOUT		:= pcloudcc

ifeq ($(BUILD), debug)
    CFLAGS   += -g -O0 -DDEBUG -Wall -D_FILE_OFFSET_BITS=64 -DFUSE_USE_VERSION=$(FUSE_USE_VERSION) -DPSYNC_SSL_DEBUG_LEVEL=$(SSLDBGLVL)
    CXXFLAGS += -g -O0 -DDEBUG -Wall -D_FILE_OFFSET_BITS=64 -DFUSE_USE_VERSION=$(FUSE_USE_VERSION) -DPSYNC_SSL_DEBUG_LEVEL=$(SSLDBGLVL)
    DEBUGSRC := $(wildcard $(LIBDIR)/debug/*.c)
    DEBUGOBJ := $(notdir $(DEBUGSRC:%.c=%.o))
    COBJ     += $(DEBUGOBJ)
else ifeq ($(BUILD), release)
    CFLAGS   += -O2 -DNDEBUG $(HARDEN_CFLAGS) -D_FILE_OFFSET_BITS=64 -DFUSE_USE_VERSION=$(FUSE_USE_VERSION) -DPSYNC_SSL_DEBUG_LEVEL=$(SSLDBGLVL)
    CXXFLAGS += -O2 -DNDEBUG $(HARDEN_CFLAGS) -D_FILE_OFFSET_BITS=64 -DFUSE_USE_VERSION=$(FUSE_USE_VERSION) -DPSYNC_SSL_DEBUG_LEVEL=$(SSLDBGLVL)
    COMMONFLAGS := $(filter-out -fsanitize=address,$(COMMONFLAGS))
    LIBLDFLAGS  := $(filter-out -fsanitize=address,$(LIBLDFLAGS))
    EXECLDFLAGS := $(filter-out -fsanitize=address,$(EXECLDFLAGS)) $(HARDEN_LDFLAGS)
else
    $(error Invalid BUILD. Use 'debug' or 'release')
endif

ifneq ($(UNAME_S),Darwin)
    CFLAGS   += -D_GNU_SOURCE
    CXXFLAGS += -D_GNU_SOURCE
endif

CFLAGS		+= $(DIST_CFLAGS)
CXXFLAGS	+= $(DIST_CXXFLAGS)
LIBLDFLAGS	+= $(LDFLAGS)
EXECLDFLAGS	+= $(LDFLAGS)

TARGETS := $(EXECOUT)
ifeq ($(STATIC), 0)
    TARGETS += $(LIBOUT)
    EXECLDFLAGS += -L. -lpcloudcc_lib
else
    EXECLDFLAGS += $(LIBLDFLAGS)
endif

.PHONY: all clean install uninstall

all: $(TARGETS)

clean:
	rm -f $(COBJ) $(CPPOBJ) $(EXECOUT) $(LIBOUT)

$(EXECOUT): $(CPPOBJ) $(if $(filter 0,$(STATIC)),$(LIBOUT),$(COBJ))
	$(CXX) -o $@ $(CPPOBJ) $(if $(filter 0,$(STATIC)),,$(COBJ)) $(EXECLDFLAGS)

$(CPPOBJ): %.o: $(SRCDIR)/%.cpp
	$(CXX) $(CXXFLAGS) -c -o $@ $<

$(DEBUGOBJ): %.o: $(LIBDIR)/debug/%.c
	$(CC) $(CFLAGS) -c -o $@ $<

$(filter-out $(DEBUGOBJ),$(COBJ)): %.o: $(LIBDIR)/%.c
	$(CC) $(CFLAGS) -c -o $@ $<

$(LIBOUT): $(COBJ)
	$(CC) -shared -fPIC -o $@ $^ $(LIBLDFLAGS)

install:
	mkdir -p $(DESTDIR)/bin
	install -m 755 pcloudcc $(DESTDIR)/bin/pcloudcc
ifeq ($(STATIC), 0)
	mkdir -p $(DESTDIR)/lib
	install -m 755 $(LIBOUT) $(DESTDIR)/lib/$(LIBOUT)
endif

uninstall:
	rm -f $(DESTDIR)/bin/pcloudcc
	rm -f $(DESTDIR)/lib/$(LIBOUT)

# ---------------------------------------------------------------------------
# Unit tests (Linux / GNU ld) — link against actual production code in pclsync/
# ---------------------------------------------------------------------------
UNIT_DIR    := tests/unit-tests
TESTS_DIR   := tests
HELPERS_DIR := tests/helpers

TEST_CFLAGS   := -D_POSIX_C_SOURCE=200809L
TEST_CXXFLAGS := -D_POSIX_C_SOURCE=200809L

TEST_BINS := \
	tests/test_pdbg_path \
	tests/test_ptools_params \
	tests/test_pfs_lock_ordering \
	tests/test_ptask_free \
	tests/test_prun \
	tests/test_ptools_errptr \
	tests/test_read_response \
	tests/test_signal_safety \
	tests/test_ptree \
	tests/test_pintervaltree \
	tests/test_pfstasks_tree \
	tests/test_pfstasks_db \
	tests/test_plocks \
	tests/test_pfsupload \
	tests/test_ppagecache \
	tests/test_pfs_helpers \
	tests/test_pdiff_helpers \
	tests/test_plocalscan_helpers \
	tests/test_pcl26j_free

.PHONY: test tests check clean-tests

test: check

tests: $(TEST_BINS)

check: tests
	@rc=0; \
	for t in $(TEST_BINS); do \
		echo "=== $$t ==="; \
		$$t || rc=$$?; \
	done; \
	exit $$rc

clean-tests:
	rm -f $(TEST_BINS)

tests/test_pdbg_path: $(UNIT_DIR)/test_pdbg_path.c $(LIBDIR)/pdbg.c $(LIBDIR)/pmem.c $(LIBDIR)/putil.c $(LIBDIR)/ppath.c tests/stubs/test_stubs.c
	$(CC) $(TEST_CFLAGS) $(CFLAGS) -o $@ $^

tests/test_ptools_params: $(UNIT_DIR)/test_ptools_params.c $(LIBDIR)/ptools.c $(LIBDIR)/pdbg.c $(LIBDIR)/pmem.c $(LIBDIR)/putil.c $(LIBDIR)/ppath.c tests/stubs/test_stubs.c
	$(CC) $(TEST_CFLAGS) $(CFLAGS) -o $@ $^

tests/test_pfs_lock_ordering: $(UNIT_DIR)/test_pfs_lock_ordering.c
	$(CC) $(TEST_CFLAGS) $(CFLAGS) -o $@ $< -lpthread

tests/test_ptask_free: $(UNIT_DIR)/test_ptask_free.c $(LIBDIR)/ptask_free.c
	$(CC) $(TEST_CFLAGS) $(CFLAGS) -o $@ $^ \
		-Wl,--wrap=pthread_mutex_lock \
		-Wl,--wrap=pthread_mutex_unlock \
		-Wl,--wrap=pmem_free \
		-lpthread

tests/test_prun: $(UNIT_DIR)/test_prun.c $(LIBDIR)/prun.c $(LIBDIR)/pdbg.c $(LIBDIR)/pmem.c $(LIBDIR)/putil.c $(LIBDIR)/ppath.c tests/stubs/test_stubs.c
	$(CC) -D_POSIX_C_SOURCE=199309L $(CFLAGS) -o $@ $^ \
		-Wl,--wrap=pthread_create \
		-Wl,--wrap=pthread_attr_destroy \
		-Wl,--wrap=malloc \
		-Wl,--wrap=free \
		-lpthread

tests/test_ptools_errptr: $(UNIT_DIR)/test_ptools_errptr.c $(LIBDIR)/ptools.c $(LIBDIR)/pdbg.c $(LIBDIR)/pmem.c $(LIBDIR)/putil.c $(LIBDIR)/ppath.c tests/stubs/test_stubs.c
	$(CC) $(TEST_CFLAGS) $(CFLAGS) -o $@ $^ \
		-Wl,--wrap=malloc \
		-Wl,--wrap=free

tests/test_ptree: $(UNIT_DIR)/test_ptree.c $(LIBDIR)/ptree.c $(LIBDIR)/pdbg.c $(LIBDIR)/pmem.c $(LIBDIR)/putil.c $(LIBDIR)/ppath.c tests/stubs/test_stubs.c
	$(CC) $(TEST_CFLAGS) $(CFLAGS) -o $@ $^

tests/test_pintervaltree: $(UNIT_DIR)/test_pintervaltree.c $(LIBDIR)/pintervaltree.c $(LIBDIR)/ptree.c $(LIBDIR)/pdbg.c $(LIBDIR)/pmem.c $(LIBDIR)/putil.c $(LIBDIR)/ppath.c tests/stubs/test_stubs.c
	$(CC) $(TEST_CFLAGS) $(CFLAGS) -o $@ $^

tests/test_pfstasks_tree: $(UNIT_DIR)/test_pfstasks_tree.c $(LIBDIR)/pfstasks_tree.c $(LIBDIR)/ptree.c $(LIBDIR)/pdbg.c $(LIBDIR)/pmem.c $(LIBDIR)/putil.c $(LIBDIR)/ppath.c tests/stubs/test_stubs.c
	$(CC) $(TEST_CFLAGS) $(CFLAGS) -o $@ $^

tests/test_pfstasks_db: $(UNIT_DIR)/test_pfstasks_db.c $(HELPERS_DIR)/psql_test_helpers.c
	$(CC) $(TEST_CFLAGS) $(CFLAGS) -I$(HELPERS_DIR) -o $@ $^ -lsqlite3

tests/test_plocks: $(UNIT_DIR)/test_plocks.c $(LIBDIR)/plocks.c $(LIBDIR)/pdbg.c $(LIBDIR)/pmem.c $(LIBDIR)/putil.c $(LIBDIR)/ppath.c tests/stubs/test_stubs.c
	$(CC) $(TEST_CFLAGS) $(CFLAGS) -o $@ $^ -lpthread

tests/test_pfsupload: $(UNIT_DIR)/test_pfsupload.c $(LIBDIR)/pfsupload_send.c $(LIBDIR)/pdbg.c $(LIBDIR)/pmem.c $(LIBDIR)/putil.c $(LIBDIR)/ppath.c tests/stubs/test_stubs.c
	$(CC) $(TEST_CFLAGS) $(CFLAGS) -o $@ $^ \
		-Wl,--wrap=papi_send

tests/test_ppagecache: $(UNIT_DIR)/test_ppagecache.c $(LIBDIR)/ppagecache_helpers.c $(LIBDIR)/pcrc32c.c $(LIBDIR)/pdbg.c $(LIBDIR)/pmem.c $(LIBDIR)/putil.c $(LIBDIR)/ppath.c tests/stubs/test_stubs.c
	$(CC) $(TEST_CFLAGS) $(CFLAGS) -o $@ $^

tests/test_pfs_helpers: $(UNIT_DIR)/test_pfs_helpers.c $(LIBDIR)/pfs_helpers.c $(LIBDIR)/pfstasks_tree.c $(LIBDIR)/ptree.c $(LIBDIR)/pcrc32c.c $(LIBDIR)/pdbg.c $(LIBDIR)/pmem.c $(LIBDIR)/putil.c $(LIBDIR)/ppath.c tests/stubs/test_stubs.c
	$(CC) $(TEST_CFLAGS) $(CFLAGS) -o $@ $^ \
		-Wl,--wrap=pfs_crpt_plain_size \
		-Wl,--wrap=pfs_task_get_folder_tasks_rdlocked \
		-Wl,--wrap=ptimer_time

tests/test_plocalscan_helpers: $(UNIT_DIR)/test_plocalscan_helpers.c $(LIBDIR)/plocalscan_helpers.c $(LIBDIR)/plist.c $(LIBDIR)/pdbg.c $(LIBDIR)/pmem.c $(LIBDIR)/putil.c $(LIBDIR)/ppath.c tests/stubs/test_stubs.c
	$(CC) $(TEST_CFLAGS) $(CFLAGS) -o $@ $^ \
		-Wl,--wrap=psync_is_name_to_ignore \
		-Wl,--wrap=psync_send_backup_del_event

tests/test_pcl26j_free: $(UNIT_DIR)/test_pcl26j_free.c $(LIBDIR)/ptree.c $(LIBDIR)/pmem.c $(LIBDIR)/pdbg.c $(LIBDIR)/putil.c $(LIBDIR)/ppath.c tests/stubs/test_stubs.c
	$(CC) $(TEST_CFLAGS) $(CFLAGS) -o $@ $^ \
		-Wl,--wrap=malloc \
		-Wl,--wrap=free

tests/test_pdiff_helpers: $(UNIT_DIR)/test_pdiff_helpers.c $(LIBDIR)/pdiff_helpers.c $(LIBDIR)/pdbg.c $(LIBDIR)/pmem.c $(LIBDIR)/putil.c $(LIBDIR)/ppath.c tests/stubs/test_stubs.c
	$(CC) $(TEST_CFLAGS) $(CFLAGS) -o $@ $^ \
		-Wl,--wrap=papi_find_result \
		-Wl,--wrap=papi_check_result \
		-Wl,--wrap=psql_bind_uint \
		-Wl,--wrap=psql_bind_lstr \
		-Wl,--wrap=psql_bind_null \
		-Wl,--wrap=psql_bind_double

tests/test_read_response: $(UNIT_DIR)/test_read_response.cpp rpcclient.cpp tests/stubs/test_stubs_cpp.c
	$(CXX) $(TEST_CXXFLAGS) $(CXXFLAGS) -o $@ $^

tests/test_signal_safety: $(TESTS_DIR)/test_signal_safety.c
	$(CC) -D_DEFAULT_SOURCE -D_POSIX_C_SOURCE=200809L -o $@ $< -lpthread -lrt
