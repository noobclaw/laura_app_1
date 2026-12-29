package com.lauraco.panlio

import androidx.compose.runtime.*
import androidx.compose.material3.*
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.ui.draw.clip
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontFamily
import kotlinx.coroutines.*

@Composable fun Brand() {
    Box(Modifier.fillMaxWidth(),contentAlignment=Alignment.Center) {
        Image(painterResource(R.mipmap.ic_launcher),"Panlio",Modifier.size(88.dp).clip(RoundedCornerShape(24.dp)))
    }
}
@Composable fun Kitchen.SettingsView() {
    var choose by remember { mutableStateOf(false) }
    val scope=rememberCoroutineScope()
    val open=rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { path ->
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
        Pill("US 236.6 ml",!w.metric) { update(w.copy(metric=false)) }
        Pill(t("metric")+" 250 ml",w.metric) { update(w.copy(metric=true)) }
    }
    Filters()
    StoreControls()
    Pill(t("backup")+" · .mealpack") { save.launch("Panlio-"+w.revision+".mealpack") }
    Pill(t("load_backup")+" · .mealpack") { open.launch(arrayOf("*/*")) }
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
    Pill(t("rate")) { review() }
}
@Composable fun Kitchen.LegalLinks() {
    Row {
        TextButton(onClick={ link(privacyURL) },modifier=Modifier.weight(1f)) { Text(t("privacy")) }
        TextButton(onClick={ link(termsURL) },modifier=Modifier.weight(1f)) { Text(t("terms")) }
    }
}
@Composable fun Kitchen.StoreControls() {
    Pill(t("restore")) { store.connect() }
    Pill(t("manage")) { runCatching { store.manage(activity) }.onFailure { error="failed" } }
    if(store.failed) Text(t("failed"),color=honey)
}
@Composable fun Kitchen.PaywallView() {
    var selected by remember { mutableStateOf(Tier.annual) }
    LaunchedEffect(Unit) { store.connect() }
    Brand()
    Text("Panlio Pro",fontFamily=FontFamily.Serif,fontSize=32.sp,fontWeight=FontWeight.Bold)
    wall?.takeIf { it!="settings" }?.let { Heading(t(it)) }
    Text(t("pitch"))
    Tier.entries.forEach { tier ->
        val price=store.price(tier) ?: "…"
        Box(Modifier.clickable { selected=tier }) {
            Tile(selected==tier) {
                Row(verticalAlignment=Alignment.CenterVertically) {
                    Text((if(selected==tier) "● " else "○ ")+t(tier.name),Modifier.weight(1f),fontWeight=FontWeight.Bold)
                    Text(price,fontWeight=FontWeight.Bold,fontSize=if(tier==Tier.annual) 23.sp else 17.sp)
                }
                if(tier==Tier.annual && store.eligible) Text(t("trial")+" "+price+" · "+t("annual"),color=sage)
            }
        }
    }
    if(store.pro) Text(t("active"))
    val price=store.price(selected)
    MainButton(t(selected.cta(store.eligible))+" · "+(price ?: "…")+" · "+t(selected.name),price!=null && !store.pro && store.ready) {
        store.buy(activity,selected)
    }
    TextButton(onClick={ wall=null }) { Text(t("free_plan")) }
    Text(t("legal"),fontSize=13.sp,lineHeight=18.sp)
    StoreControls()
    LegalLinks()
}
