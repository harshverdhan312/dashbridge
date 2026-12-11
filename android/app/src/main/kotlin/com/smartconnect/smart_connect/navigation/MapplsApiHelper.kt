package com.smartconnect.smart_connect.navigation

import android.content.Context
import com.mappls.sdk.geojson.Point
import com.mappls.sdk.maps.Mappls
import com.mappls.sdk.services.api.OnResponseCallback
import com.mappls.sdk.services.api.autosuggest.MapplsAutoSuggest
import com.mappls.sdk.services.api.autosuggest.MapplsAutosuggestManager
import com.mappls.sdk.services.api.autosuggest.model.AutoSuggestAtlasResponse
import com.mappls.sdk.services.api.directions.DirectionsCriteria
import com.mappls.sdk.services.api.directions.MapplsDirectionManager
import com.mappls.sdk.services.api.directions.MapplsDirections
import com.mappls.sdk.services.api.directions.models.DirectionsResponse
import com.mappls.sdk.services.api.placedetail.MapplsPlaceDetail
import com.mappls.sdk.services.api.placedetail.MapplsPlaceDetailManager
import com.mappls.sdk.services.api.placedetail.model.PlaceDetailResponse
import io.flutter.plugin.common.MethodChannel

object MapplsApiHelper {
    fun ensureInitialized(context: Context): Boolean {
        return runCatching {
            if (!Mappls.hasInstance()) {
                Mappls.getInstance(context.applicationContext)
            }
            true
        }.getOrDefault(false)
    }

    fun searchAutoSuggest(
        context: Context,
        query: String,
        proximityLat: Double?,
        proximityLng: Double?,
        result: MethodChannel.Result,
    ) {
        if (!ensureInitialized(context)) {
            result.error("MAPPLS_INIT_ERROR", "Mappls SDK failed to initialize.", null)
            return
        }

        val builder = MapplsAutoSuggest.builder()
            .query(query)
        if (proximityLat != null && proximityLng != null) {
            builder.setLocation(proximityLat, proximityLng)
        }

        MapplsAutosuggestManager.newInstance(builder.build()).call(
            object : OnResponseCallback<AutoSuggestAtlasResponse> {
                override fun onSuccess(response: AutoSuggestAtlasResponse?) {
                    val items = response?.suggestedLocations.orEmpty().map { loc ->
                        mapOf(
                            "destinationId" to (loc.mapplsPin ?: "${loc.placeName}_${loc.orderIndex}"),
                            "name" to (loc.placeName ?: query),
                            "formattedAddress" to (loc.placeAddress ?: loc.placeName ?: ""),
                            "latitude" to (loc.latitude ?: loc.entryLatitude),
                            "longitude" to (loc.longitude ?: loc.entryLongitude),
                            "mapplsPin" to loc.mapplsPin,
                            "distanceMeters" to loc.distance,
                        )
                    }
                    result.success(items)
                }

                override fun onError(code: Int, message: String?) {
                    result.error(
                        "MAPPLS_SEARCH_ERROR",
                        "Mappls AutoSuggest failed ($code): ${message ?: "Unknown error"}",
                        null,
                    )
                }
            },
        )
    }

    fun resolvePlacePin(
        context: Context,
        mapplsPin: String,
        result: MethodChannel.Result,
    ) {
        if (!ensureInitialized(context)) {
            result.error("MAPPLS_INIT_ERROR", "Mappls SDK failed to initialize.", null)
            return
        }

        val request = MapplsPlaceDetail.builder()
            .mapplsPin(mapplsPin)
            .build()

        MapplsPlaceDetailManager.newInstance(request).call(
            object : OnResponseCallback<PlaceDetailResponse> {
                override fun onSuccess(response: PlaceDetailResponse?) {
                    val lat = response?.latitude
                    val lng = response?.longitude
                    if (lat == null || lng == null) {
                        result.error(
                            "MAPPLS_PIN_NO_COORDS",
                            "Place detail returned no coordinates for $mapplsPin",
                            null,
                        )
                        return
                    }
                    result.success(
                        mapOf(
                            "latitude" to lat,
                            "longitude" to lng,
                            "name" to response.placeName,
                            "address" to response.address,
                            "mapplsPin" to response.mapplsPin,
                        ),
                    )
                }

                override fun onError(code: Int, message: String?) {
                    result.error(
                        "MAPPLS_PIN_ERROR",
                        "Mappls PlaceDetail failed ($code): ${message ?: "Unknown error"}",
                        null,
                    )
                }
            },
        )
    }

    fun calculateDirections(
        context: Context,
        originLat: Double,
        originLng: Double,
        destLat: Double,
        destLng: Double,
        result: MethodChannel.Result,
    ) {
        if (!ensureInitialized(context)) {
            result.error("MAPPLS_INIT_ERROR", "Mappls SDK failed to initialize.", null)
            return
        }

        val request = MapplsDirections.builder()
            .origin(Point.fromLngLat(originLng, originLat))
            .destination(Point.fromLngLat(destLng, destLat))
            .profile(DirectionsCriteria.PROFILE_DRIVING)
            .resource(DirectionsCriteria.RESOURCE_ROUTE_ETA)
            .overview(DirectionsCriteria.OVERVIEW_FULL)
            .geometries(DirectionsCriteria.GEOMETRY_POLYLINE6)
            .steps(true)
            .build()

        MapplsDirectionManager.newInstance(request).call(
            object : OnResponseCallback<DirectionsResponse> {
                override fun onSuccess(response: DirectionsResponse?) {
                    val route = response?.routes()?.firstOrNull()
                    if (route == null) {
                        result.error("MAPPLS_NO_ROUTE", "Mappls returned no driving route.", null)
                        return
                    }

                    val polyline = route.getCoordinates().map { pt ->
                        listOf(pt.latitude(), pt.longitude())
                    }

                    val stepsList = mutableListOf<Map<String, Any?>>()
                    for (leg in route.legs().orEmpty()) {
                        for (step in leg.steps().orEmpty()) {
                            val maneuver = step.maneuver()
                            val loc = maneuver?.location() ?: continue
                            stepsList.add(
                                mapOf(
                                    "instruction" to (maneuver.instruction() ?: maneuver.shortInstruction() ?: ""),
                                    "streetName" to (step.name() ?: ""),
                                    "maneuverType" to (maneuver.type() ?: "continue"),
                                    "maneuverModifier" to (maneuver.modifier() ?: ""),
                                    "distanceMeters" to step.distance(),
                                    "durationSeconds" to step.duration(),
                                    "latitude" to loc.latitude(),
                                    "longitude" to loc.longitude(),
                                ),
                            )
                        }
                    }

                    result.success(
                        mapOf(
                            "totalDistanceMeters" to (route.distance() ?: 0.0),
                            "totalDurationSeconds" to (route.duration() ?: 0.0),
                            "polyline" to polyline,
                            "steps" to stepsList,
                        ),
                    )
                }

                override fun onError(code: Int, message: String?) {
                    result.error(
                        "MAPPLS_DIRECTIONS_ERROR",
                        "Mappls Directions failed ($code): ${message ?: "Unknown error"}",
                        null,
                    )
                }
            },
        )
    }
}
