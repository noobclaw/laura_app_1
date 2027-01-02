package com.lauraco.panlio

import androidx.compose.runtime.*
import androidx.compose.material3.*
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontFamily
import kotlinx.coroutines.*

@Composable fun Brand() {
    Box(Modifier.fillMaxWidth(),contentAlignment=Alignment.Center) {
        Image(painterResource(R.drawable.panlio_brand),"Panlio",Modifier.size(88.dp).shadow(7.dp,RoundedCornerShape(24.dp)).clip(RoundedCornerShape(24.dp)))
    }
}
@Composable fun Kitchen.SettingsView() {
    var choose by remember { mutableStateOf(false) }
    val scope=rememberCoroutineScope()
    val openBackup=rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { path ->
        if(path!=null) scope.launch {
            try { pending=withContext(Dispatchers.IO) { Workspace.decode(bytes(path)) } }
            catch(e:Exception) { if(isActive) error="failed" }
        }
    }
    val save=rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("application/octet-stream")) { uri ->
        if(uri!=null) runCatching { requireNotNull(activity.contentResolver.openOutputStream(uri)).use { it.write(w.snapshot()) } }.onFailure { error="failed" }
    }
    Box(Modifier.clickable { wall="settings" }) {
        Tile {
            Row(verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(14.dp)) {
                Image(painterResource(R.mipmap.ic_launcher),null,Modifier.size(62.dp).clip(RoundedCornerShape(14.dp)))
                Heading("Panlio Pro")
                Text(store.active?.let { t(it.name) } ?: "›")
            }
        }
    }
    Box {
        Pill(t("language")+" · "+names[languages.indexOf(w.language).coerceAtLeast(0)]+" ⌄") { choose=true }
        DropdownMenu(expanded=choose,onDismissRequest={ choose=false }) {
            languages.forEachIndexed { i,l -> DropdownMenuItem(text={ Text(names[i]) },onClick={ update(w.copy(language=l)); choose=false }) }
        }
    }
    LegalLinks()
    Text(t("units"))
    Strip {
        Pill(t("us_cup"),!w.metric) { update(w.copy(metric=false)) }
        Pill(t("metric"),w.metric) { update(w.copy(metric=true)) }
    }
    Pill(t("filters")) { page="filters" }
    if (store.pro) Text(t("active"),fontSize=13.sp)
    StoreControls()
    Pill(t("backup")) { save.launch("Panlio-"+w.revision+".mealpack") }
    Pill(t("load_backup")) { openBackup.launch(arrayOf("*/*")) }
    val other=pending
    if(other!=null) Tile {
        Heading(t(if(w.conflict(other)) "conflict" else "preview"))
        Text("r"+w.revision+" → r"+other.revision+" · "+timestamp(other.stamp))
        Text(t("recipes")+" "+w.recipes.size+" → "+other.recipes.size)
        Text(t("plan")+" "+w.meals.size+" → "+other.meals.size)
        Text(t("pantry")+" "+w.lots.size+" → "+other.lots.size)
        Text(t("list")+" "+w.checked.size+" → "+other.checked.size)
        remember(w,other) { w.changes(other) }.forEach { Text(it,fontSize=13.sp) }
        Text(t("diff_hint"),fontSize=13.sp)
        Pill(t("replace")) { if(update(other)) pending=null }
        Pill(lock("merge")) { if(gate(Action.merge) && update(w.merge(other))) pending=null }
        Pill(t("cancel")) { pending=null }
    }
    Pill(t("rate")) { link("https://play.google.com/store/apps/details?id="+activity.packageName) }
}
@Composable fun Kitchen.LegalLinks() {
    Row {
        TextButton(onClick={ link(privacyURL) },modifier=Modifier.weight(1f)) { Text(t("privacy")) }
        TextButton(onClick={ link(termsURL) },modifier=Modifier.weight(1f)) { Text(t("terms")) }
    }
}
@Composable fun Kitchen.StoreControls() {
    if (store.restoring) CircularProgressIndicator()
    else store.restoreResult?.let { Text(t(it),color=sage) }
    TextButton(onClick={ store.restore() },enabled=!store.restoring && !store.busy) { Text(t("restore")) }
    TextButton(onClick={ runCatching { store.manage(activity) }.onFailure { error="failed" } }) { Text(t("manage")) }
    if (store.failed) Text(t("failed"),color=honey)
}

@Composable fun Kitchen.PaywallView() {
    Column(Modifier.fillMaxWidth(),horizontalAlignment=Alignment.CenterHorizontally,
        verticalArrangement=Arrangement.spacedBy(10.dp)) {
        Brand()
        Text("Panlio Pro",fontFamily=FontFamily.Serif,fontSize=34.sp,fontWeight=FontWeight.Bold)
        Column {
            listOf("templates","auto_stock","unlimited").forEach { key ->
                Text("✓  "+t(key),fontSize=15.sp)
            }
        }
        val active = store.active
        val price = store.price(Tier.entries.single())
        when {
            active != null -> {
                Badge("Panlio Pro · "+t(active.name),sage)
                Text(t("active"))
            }
            store.fetching || (!store.ready && !store.failed && !store.busy) -> CircularProgressIndicator()
            store.failed || price == null -> {
                Text(t("store_error"))
                Pill(t("retry")) { store.connect() }
            }
            else -> {
                AnnualPlan(price)
                MainButton(t(Tier.annual.cta(store.eligible)),store.ready && !store.restoring) {
                    store.buy(activity)
                }
            }
        }
        if (!store.pro) TextButton(onClick={ wall=null }) { Text(t("free_plan")) }
        Text(t("legal"),fontSize=13.sp,lineHeight=18.sp)
        StoreControls()
        LegalLinks()
    }
}

@Composable private fun Kitchen.AnnualPlan(price: String) {
    Box(Modifier.shadow(4.dp,RoundedCornerShape(20.dp))) {
        Tile(selected=true) {
            Row(verticalAlignment=Alignment.CenterVertically) {
                Text(t(Tier.annual.name),Modifier.weight(1f),fontWeight=FontWeight.Bold)
                Column(horizontalAlignment=Alignment.End) {
                    Text(price,fontWeight=FontWeight.Bold,fontSize=22.sp)
                    Text(t("per_year"),fontSize=13.sp)
                }
            }
            if (store.eligible) {
                Text(String.format(t("trial"),price),color=MaterialTheme.colorScheme.primary,fontSize=14.sp)
            }
        }
    }
}
