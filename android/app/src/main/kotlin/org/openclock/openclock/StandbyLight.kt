package org.openclock.openclock

import android.content.Context
import android.hardware.*
import io.flutter.plugin.common.EventChannel

internal class StandbyLight(context: Context) : EventChannel.StreamHandler, SensorEventListener {
    private val manager = context.getSystemService(Context.SENSOR_SERVICE) as SensorManager
    private var sink: EventChannel.EventSink? = null
    private var previous = -1
    override fun onListen(args: Any?, events: EventChannel.EventSink) {
        sink = events
        previous = -1
        val light = manager.getDefaultSensor(Sensor.TYPE_LIGHT)
        if (light == null || !manager.registerListener(this, light, 1000000)) events.endOfStream()
    }
    override fun onCancel(args: Any?) { manager.unregisterListener(this); sink = null }
    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}
    override fun onSensorChanged(event: SensorEvent) {
        val lux = event.values[0]
        val band = when { lux < 8 -> 0; lux < 60 -> 1; lux < 400 -> 2; else -> 3 }
        if (band != previous) { previous = band; sink?.success(band) }
    }
}
