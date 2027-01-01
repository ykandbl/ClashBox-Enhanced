//go:build ohos && cgo

package platform

/*
#cgo LDFLAGS: -lnet_connection
#include <network/netmanager/net_connection.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdint.h>

static pthread_mutex_t cb_netbind_mu = PTHREAD_MUTEX_INITIALIZER;
static int cb_netbind_watch_init = 0;
static atomic_int cb_netbind_watched = 0;
static atomic_uint_fast32_t cb_netbind_gen = 1;
static atomic_uint_fast64_t cb_netbind_cached = 0;

static void cb_netbind_invalidate(void) {
	atomic_fetch_add_explicit(&cb_netbind_gen, 1, memory_order_acq_rel);
	atomic_store_explicit(&cb_netbind_cached, 0, memory_order_release);
}

static void cb_on_net_available(NetConn_NetHandle *handle) {
	(void)handle;
	cb_netbind_invalidate();
}

static void cb_on_net_caps(NetConn_NetHandle *handle, NetConn_NetCapabilities *caps) {
	(void)handle;
	(void)caps;
	// Capability transitions (e.g. Wi-Fi losing VALIDATED while 5G stays online)
	// must invalidate the cached physical netId immediately so outbound sockets
	// do not stay pinned to a dead Wi-Fi interface.
	cb_netbind_invalidate();
}

static void cb_on_net_props(NetConn_NetHandle *handle, NetConn_ConnectionProperties *props) {
	(void)handle;
	(void)props;
	cb_netbind_invalidate();
}

static void cb_on_net_lost(NetConn_NetHandle *handle) {
	(void)handle;
	cb_netbind_invalidate();
}

static void cb_on_net_unavailable(void) {
	cb_netbind_invalidate();
}

static void cb_on_net_block(NetConn_NetHandle *handle, bool blocked) {
	(void)handle;
	(void)blocked;
}

static int cb_net_rank(NetConn_NetHandle *handle) {
	NetConn_NetCapabilities caps;
	if (OH_NetConn_GetNetCapabilities(handle, &caps) != 0) {
		return -1;
	}
	int32_t count = caps.bearerTypesSize;
	if (count > NETCONN_MAX_BEARER_TYPE_SIZE) {
		count = NETCONN_MAX_BEARER_TYPE_SIZE;
	}
	int bearer_rank = 1;
	for (int32_t i = 0; i < count; i++) {
		if (caps.bearerTypes[i] == NETCONN_BEARER_VPN) {
			return -1;
		}
		if (caps.bearerTypes[i] == NETCONN_BEARER_ETHERNET) {
			if (bearer_rank < 4) bearer_rank = 4;
		} else if (caps.bearerTypes[i] == NETCONN_BEARER_WIFI) {
			if (bearer_rank < 3) bearer_rank = 3;
		} else if (caps.bearerTypes[i] == NETCONN_BEARER_CELLULAR) {
			if (bearer_rank < 2) bearer_rank = 2;
		}
	}

	int has_internet = 0;
	int is_validated = 0;
	int is_portal = 0;
	int32_t cap_count = caps.netCapsSize;
	if (cap_count > NETCONN_MAX_CAP_SIZE) {
		cap_count = NETCONN_MAX_CAP_SIZE;
	}
	for (int32_t i = 0; i < cap_count; i++) {
		if (caps.netCaps[i] == NETCONN_NET_CAPABILITY_INTERNET) {
			has_internet = 1;
		} else if (caps.netCaps[i] == NETCONN_NET_CAPABILITY_VALIDATED) {
			is_validated = 1;
		} else if (caps.netCaps[i] == NETCONN_NET_CAPABILITY_PORTAL) {
			is_portal = 1;
		}
	}

	// Prefer a validated, non-portal physical network (e.g. validated 5G = 22
	// beats unvalidated/no-internet Wi-Fi = 13 or captive portal Wi-Fi = 3).
	if (has_internet && is_validated && !is_portal) {
		return 20 + bearer_rank;
	}
	if (has_internet && !is_portal) {
		return 10 + bearer_rank;
	}
	return bearer_rank;
}

static int cb_read_cached_net(NetConn_NetHandle *out) {
	if (atomic_load_explicit(&cb_netbind_watched, memory_order_acquire) == 0) {
		return 0;
	}
	uint32_t gen = atomic_load_explicit(&cb_netbind_gen, memory_order_acquire);
	uint64_t packed = atomic_load_explicit(&cb_netbind_cached, memory_order_acquire);
	if (packed == 0 || (uint32_t)(packed >> 32) != gen) {
		return 0;
	}
	int32_t net_id = (int32_t)(packed & 0xFFFFFFFFu);
	if (net_id <= 0) {
		return 0;
	}
	out->netId = net_id;
	return 1;
}

static int32_t cb_resolve_physical_net(NetConn_NetHandle *out, int force_refresh, int *from_cache) {
	*from_cache = 0;
	if (!force_refresh && cb_read_cached_net(out)) {
		*from_cache = 1;
		return 0;
	}

	pthread_mutex_lock(&cb_netbind_mu);
	if (!cb_netbind_watch_init) {
		static NetConn_NetConnCallback callbacks = {
			.onNetworkAvailable = cb_on_net_available,
			.onNetCapabilitiesChange = cb_on_net_caps,
			.onConnetionProperties = cb_on_net_props,
			.onNetLost = cb_on_net_lost,
			.onNetUnavailable = cb_on_net_unavailable,
			.onNetBlockStatusChange = cb_on_net_block,
		};
		uint32_t cb_id = 0;
		cb_netbind_watch_init = 1;
		if (OH_NetConn_RegisterDefaultNetConnCallback(&callbacks, &cb_id) == 0) {
			atomic_store_explicit(&cb_netbind_watched, 1, memory_order_release);
		}
	}
	if (!force_refresh && cb_read_cached_net(out)) {
		pthread_mutex_unlock(&cb_netbind_mu);
		*from_cache = 1;
		return 0;
	}

	uint32_t gen_before = atomic_load_explicit(&cb_netbind_gen, memory_order_acquire);
	NetConn_NetHandle candidate = {0};
	int32_t rc = OH_NetConn_GetDefaultNet(&candidate);
	int found = 0;
	int best_rank = -1;
	if (rc == 0 && candidate.netId > 0) {
		int def_rank = cb_net_rank(&candidate);
		if (def_rank >= 20) {
			found = 1;
			best_rank = def_rank;
		} else if (def_rank > 0) {
			best_rank = def_rank;
			found = 1;
		}
	}

	// If default network is the VPN itself, unavailable, or not yet validated,
	// scan all active handles and choose the highest-ranked physical network.
	if (best_rank < 20) {
		NetConn_NetHandleList list;
		list.netHandleListSize = 0;
		int32_t list_rc = OH_NetConn_GetAllNets(&list);
		if (list_rc == 0 && list.netHandleListSize > 0) {
			int32_t count = list.netHandleListSize;
			if (count > NETCONN_MAX_NET_SIZE) {
				count = NETCONN_MAX_NET_SIZE;
			}
			for (int32_t i = 0; i < count; i++) {
				NetConn_NetHandle h = list.netHandles[i];
				if (h.netId <= 0) continue;
				int rank = cb_net_rank(&h);
				if (rank > best_rank) {
					best_rank = rank;
					candidate = h;
					found = 1;
				}
			}
		} else if (!found && rc == 0) {
			rc = list_rc != 0 ? list_rc : -1;
		}
	}

	if (found && candidate.netId > 0) {
		out->netId = candidate.netId;
		if (atomic_load_explicit(&cb_netbind_watched, memory_order_acquire) != 0 &&
		    atomic_load_explicit(&cb_netbind_gen, memory_order_acquire) == gen_before) {
			uint64_t packed = ((uint64_t)gen_before << 32) | (uint32_t)candidate.netId;
			atomic_store_explicit(&cb_netbind_cached, packed, memory_order_release);
		}
		pthread_mutex_unlock(&cb_netbind_mu);
		return 0;
	}

	pthread_mutex_unlock(&cb_netbind_mu);
	return rc != 0 ? rc : -1;
}

static int32_t cb_bind_socket_physical(int32_t fd) {
	NetConn_NetHandle handle = {0};
	int from_cache = 0;
	int32_t rc = cb_resolve_physical_net(&handle, 0, &from_cache);
	if (rc != 0) {
		return rc;
	}
	rc = OH_NetConn_BindSocket(fd, &handle);
	if (rc != 0 && from_cache) {
		cb_netbind_invalidate();
		rc = cb_resolve_physical_net(&handle, 1, &from_cache);
		if (rc != 0) {
			return rc;
		}
		rc = OH_NetConn_BindSocket(fd, &handle);
	}
	return rc;
}
*/
import "C"
import "fmt"

// Limit concurrent Cgo calls into libnet_connection so bursty latency tests
// do not spawn dozens of idle OS threads in the Go runtime.
var netBindSem = make(chan struct{}, 8)

// InvalidatePhysicalNetCache clears the cached default physical netId.
// Called when the ArkTS side observes a network transition.
func InvalidatePhysicalNetCache() {
	C.cb_netbind_invalidate()
}

// BindSocketToPhysicalNet binds a raw socket fd directly to the active
// non-VPN physical network via HarmonyOS Network Kit C API (API 12+).
func BindSocketToPhysicalNet(fd int) error {
	netBindSem <- struct{}{}
	defer func() { <-netBindSem }()
	rc := int32(C.cb_bind_socket_physical(C.int32_t(fd)))
	if rc != 0 {
		return fmt.Errorf("OH_NetConn_BindSocket failed rc=%d", rc)
	}
	return nil
}
