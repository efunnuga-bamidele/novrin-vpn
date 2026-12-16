package org.novrin.vpn

import android.os.Bundle
import android.graphics.Color
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.viewModels
import org.novrin.vpn.ui.VpnApp
import org.novrin.vpn.ui.look.NovrinTheme

class MainActivity : ComponentActivity() {
    private val model: VpnViewModel by viewModels()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Dark bars whatever the system theme: the backdrop is always dark, so bar icons stay light.
        enableEdgeToEdge(SystemBarStyle.dark(Color.TRANSPARENT), SystemBarStyle.dark(Color.TRANSPARENT))
        setContent { NovrinTheme(style = model.style) { VpnApp(model) } }
    }
}
