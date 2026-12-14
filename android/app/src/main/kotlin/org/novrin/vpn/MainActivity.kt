package org.novrin.vpn

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.viewModels
import org.novrin.vpn.ui.NovrinVpnTheme
import org.novrin.vpn.ui.VpnApp

class MainActivity : ComponentActivity() {
    private val model: VpnViewModel by viewModels()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        setContent { NovrinVpnTheme { VpnApp(model) } }
    }
}
