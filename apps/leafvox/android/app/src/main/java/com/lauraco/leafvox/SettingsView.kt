package com.lauraco.leafvox

import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.semantics.Role
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.stringResource as tr
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

import android.content.Intent
import android.net.Uri
import java.util.Locale

@Composable fun LanguagePicker(label: String,tag: String,items: List<String>,select: (String)->Unit) {
    var expanded by remember { mutableStateOf(false) }
    fun name(id: String): String = Locale.forLanguageTag(id).let { it.getDisplayName(it) }
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text(label,Modifier.weight(1f))
        Box {
            TextButton(onClick = { expanded = true }) { Text(name(tag)+" ▾") }
            DropdownMenu(expanded = expanded,onDismissRequest = { expanded = false }) {
                items.forEach { id ->
                    DropdownMenuItem(text = { Text(name(id)) },onClick = { expanded = false; select(id) })
                }
            }
        }
    }
}
@Composable private fun StoreLinks(store: StoreManager, activity: MainActivity, showManage: Boolean) {
    fun open(url: String) {
        runCatching { activity.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url))) }
            .onFailure { store.failed = true }
    }
    TextButton(onClick = store::restorePurchases, enabled = !store.restoring) { Text(tr(R.string.restore)) }
    if (showManage) {
        TextButton(onClick = { store.manageSubscriptions(activity) }) { Text(tr(R.string.manage_subscription)) }
    }
    TextButton(onClick = { open("https://256btc.com/privacy/") }) { Text(tr(R.string.privacy)) }
    TextButton(onClick = { open("https://play.google.com/about/play-terms/") }) { Text(tr(R.string.terms)) }
}

@Composable fun SettingsView(p: SpeechController,activity: MainActivity,dark: Boolean,toggleDark: (Boolean)->Unit,
                            go: (Screen)->Unit,back: ()->Unit) {
    Column(Modifier.verticalScroll(rememberScrollState()).padding(18.dp),verticalArrangement = Arrangement.spacedBy(14.dp)) {
        Glyph(Icons.Default.ChevronLeft,tr(R.string.back),back)
        Heading(tr(R.string.settings))
        Column(Modifier.fillMaxWidth().background(Forest,Round).clickable { go(Screen.Voices) }.padding(20.dp)) {
            CompositionLocalProvider(LocalContentColor provides Color.White) {
                Heading(tr(if (p.store.pro) R.string.active_pro else R.string.pro),25)
                Text(tr(R.string.voices)+"  ›")
            }
        }
        Panel {
            LanguagePicker(tr(R.string.language),p.shelf.language,languages) { p.update(p.shelf.copy(language = it)) }
            HorizontalDivider()
            StoreLinks(p.store, activity, showManage = true)
        }
        Heading(tr(R.string.defaults),19)
        Panel {
            FilterRows(p.shelf.defaults,emptyList()) { p.update(p.shelf.copy(defaults = it)) }
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(tr(R.string.dark_mode),Modifier.weight(1f))
                Switch(checked = dark,onCheckedChange = toggleDark)
            }
        }
        Panel {
            TextButton(onClick = activity::review) { Text(tr(R.string.rate)) }
            Text(tr(R.string.about)+" · LeafVox 1.0")
        }
    }
}
@Composable fun VoicesAndPaywallView(p: SpeechController,activity: MainActivity,back: ()->Unit) {
    val store = p.store
    LaunchedEffect(Unit) {
        if (store.yearlyPrice == null && store.monthlyPrice == null) store.connect()
    }
    Column(Modifier.verticalScroll(rememberScrollState()).padding(18.dp),verticalArrangement = Arrangement.spacedBy(14.dp)) {
        TextButton(onClick = back) { Text("‹ "+tr(R.string.back)) }
        Heading(tr(R.string.voices))
        Text(tr(R.string.airplane),fontSize = 14.sp)
        Panel {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Default.VolumeUp,null,Modifier.padding(10.dp),tint = pine)
                Column(Modifier.weight(1f)) {
                    Text(tr(R.string.local_voice),fontWeight = FontWeight.Bold)
                    Text(tr(R.string.included),fontSize = 13.sp)
                }
                Icon(Icons.Default.CheckCircle,null,tint = pine)
            }
            HorizontalDivider()
            LanguagePicker(tr(R.string.speech),p.doc.lockedLanguage,speechTags) {
                p.edit(p.doc.copy(lockedLanguage = it,voiceName = null))
            }
            var expanded by remember { mutableStateOf(false) }
            val voices = remember(p.ready,p.doc.lockedLanguage) { p.availableVoices() }
            if (p.ready && voices.isEmpty()) Text(tr(R.string.voice_error))
            else if (voices.isNotEmpty()) {
                Box {
                    TextButton(onClick = { expanded = true }) { Text((p.doc.voiceName ?: voices.first().name)+" ▾") }
                    DropdownMenu(expanded = expanded,onDismissRequest = { expanded = false }) {
                        voices.forEach { voice ->
                            DropdownMenuItem(text = { Text(voice.name) },onClick = {
                                expanded = false
                                p.edit(p.doc.copy(voiceName = voice.name))
                            })
                        }
                    }
                }
            }
        }
        Box(Modifier.fillMaxWidth().background(Forest,Round)) {
            Etching(Modifier.align(Alignment.TopEnd).size(120.dp,186.dp))
            CompositionLocalProvider(LocalContentColor provides Color.White) {
                Column(Modifier.fillMaxWidth().padding(22.dp),verticalArrangement = Arrangement.spacedBy(16.dp)) {
                    Text("LeafVox",fontFamily = Serif,fontWeight = FontWeight.Bold,color = Color(0xFFFFCD83))
                    Heading(tr(if (store.pro) R.string.active_pro else R.string.pro),29)
                    HorizontalDivider(color = Color.White.copy(alpha = .24f))
                    listOf(R.string.unlimited,R.string.layout,R.string.clean).forEach { Text("✓   "+tr(it)) }
                    val active = store.activePlan
                    if (active != null) {
                        Text(tr(if (active == SubscriptionPlan.YEARLY) R.string.yearly else R.string.monthly),
                            fontWeight = FontWeight.Bold, fontSize = 18.sp)
                        Button(onClick = { store.manageSubscriptions(activity) },
                            colors = ButtonDefaults.buttonColors(containerColor = Paper, contentColor = Emerald)) {
                            Text(tr(R.string.manage_subscription))
                        }
                    } else {
                        SubscriptionOptions(store, activity)
                    }
                }
            }
        }
        Text(tr(R.string.auto_renew_terms), fontSize = 14.sp, lineHeight = 20.sp)
        Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally) {
            StoreLinks(store, activity, showManage = !store.pro)
        }
    }
}

@Composable private fun SubscriptionOptions(store: StoreManager, activity: MainActivity) {
    var selectedPlan by rememberSaveable { mutableStateOf(SubscriptionPlan.YEARLY) }
    val annual = store.yearlyPrice
    val monthly = store.monthlyPrice
    val colors = ButtonDefaults.buttonColors(containerColor = Paper, contentColor = Emerald)
    if (annual == null && monthly == null) {
        if (store.loadingProducts) {
            CircularProgressIndicator(color = Color.White)
        } else {
            Text(tr(R.string.not_available))
            Button(onClick = store::connect, colors = colors) { Text(tr(R.string.retry)) }
        }
        return
    }

    val selected = when {
        annual == null -> SubscriptionPlan.MONTHLY
        monthly == null -> SubscriptionPlan.YEARLY
        else -> selectedPlan
    }
    Column(Modifier.selectableGroup(), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        if (annual != null) {
            PlanCard(true, annual, store.yearlyHasFreeTrial, selected == SubscriptionPlan.YEARLY) {
                selectedPlan = SubscriptionPlan.YEARLY
            }
        }
        if (monthly != null) {
            PlanCard(false, monthly, false, selected == SubscriptionPlan.MONTHLY) {
                selectedPlan = SubscriptionPlan.MONTHLY
            }
        }
    }
    Button(onClick = { store.buy(activity, selected) }, enabled = !store.purchasing,
        modifier = Modifier.fillMaxWidth(), colors = colors) {
        if (store.purchasing) CircularProgressIndicator(Modifier.size(22.dp), color = Paper)
        else Text(tr(if (selected == SubscriptionPlan.YEARLY && store.yearlyHasFreeTrial)
            R.string.start_trial else R.string.subscribe))
    }
    Text(tr(R.string.preview), fontSize = 13.sp)
    if (annual == null || monthly == null) {
        Button(onClick = store::connect, enabled = !store.loadingProducts, colors = colors) { Text(tr(R.string.retry)) }
    }
}

@Composable private fun PlanCard(
    annual: Boolean, price: String, trial: Boolean, selected: Boolean, select: () -> Unit
) {
    val gold = Color(0xFFFFCD83)
    val shape = RoundedCornerShape(15.dp)
    Column(Modifier.fillMaxWidth()
        .background(Color.White.copy(alpha = if (selected) .12f else .04f), shape)
        .border(if (selected) 2.dp else 1.dp, if (selected) gold else Color.White.copy(alpha = .4f), shape)
        .selectable(selected = selected, role = Role.RadioButton, onClick = select)
        .padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Icon(if (selected) Icons.Default.CheckCircle else Icons.Default.RadioButtonUnchecked,
                contentDescription = null, tint = if (selected) gold else Color.White)
            Text(tr(if (annual) R.string.yearly else R.string.monthly), Modifier.weight(1f),
                fontWeight = FontWeight.Bold)
            if (annual) {
                Text(tr(R.string.best_value), Modifier.weight(1f, fill = false)
                    .background(gold, Round).padding(horizontal = 9.dp, vertical = 5.dp),
                    color = Emerald, fontWeight = FontWeight.Bold, fontSize = 12.sp, lineHeight = 15.sp)
            }
        }
        Text(price + tr(if (annual) R.string.per_year else R.string.per_month),
            fontWeight = FontWeight.Bold, fontSize = 21.sp, lineHeight = 26.sp)
        if (trial) Text(tr(R.string.trial_then, price), fontSize = 14.sp, lineHeight = 20.sp)
    }
}
