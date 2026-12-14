package org.novrin.vpn

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.ListItem
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import java.io.File
import org.novrin.vpn.data.ServerListResult
import org.novrin.vpn.data.ServerRepository
import org.novrin.vpn.ui.NovrinVpnTheme

/** Placeholder until Task 2's UI: lists the Surfshark locations (cached list, else fetched). */
class MainActivity : ComponentActivity() {
    private val result = mutableStateOf<ServerListResult?>(null)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        val repo = ServerRepository(File(cacheDir, "surfshark-servers.json"))
        Thread { repo.load().also { runOnUiThread { result.value = it } } }.start()
        setContent {
            NovrinVpnTheme {
                Scaffold(Modifier.fillMaxSize()) { padding ->
                    when (val r = result.value) {
                        null -> Text(stringResource(R.string.locations_loading), Modifier.padding(padding))
                        ServerListResult.Unavailable -> Text(stringResource(R.string.locations_unavailable), Modifier.padding(padding))
                        is ServerListResult.Ok -> LazyColumn(Modifier.padding(padding)) {
                            items(r.locations, key = { it.name }) { ListItem(headlineContent = { Text(it.name) }) }
                        }
                    }
                }
            }
        }
    }
}
