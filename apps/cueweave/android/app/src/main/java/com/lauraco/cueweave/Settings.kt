package com.lauraco.cueweave

import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

private const val privacyUrl = "https://256btc.com/privacy/"
private const val termsUrl = "https://play.google.com/about/play-terms/"

@Composable
private fun MainActivity.PlanCard(plan: SubscriptionPlan, price: String?, selected: Boolean, select: () -> Unit) {
    val yearly = plan == SubscriptionPlan.YEARLY
    Row(Modifier.fillMaxWidth().panel(selected)
        .selectable(selected, enabled = price != null && !store.purchasing, role = Role.RadioButton, onClick = select)
        .padding(14.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        RadioButton(selected, onClick = null, enabled = price != null)
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Text(t(if (yearly) R.string.yearly else R.string.monthly), fontWeight = FontWeight.Bold, fontSize = 16.sp)
                if (yearly && price != null) {
                    Text(t(R.string.best_value), Modifier.background(Gold, CircleShape).padding(horizontal = 9.dp, vertical = 4.dp),
                        color = Ink, fontWeight = FontWeight.Bold, fontSize = 12.sp)
                }
            }
            if (price == null) {
                Text(t(R.string.unavailable), color = Muted)
            } else {
                Text(price + t(if (yearly) R.string.per_year else R.string.per_month),
                    fontWeight = FontWeight.Bold, fontSize = 21.sp)
                if (yearly && store.yearlyHasFreeTrial) {
                    Text(t(R.string.trial_then).format(price), color = Gold, fontSize = 14.sp)
                }
            }
        }
    }
}

@Composable
private fun MainActivity.SubscriptionOptions() {
    var selectedPlan by rememberSaveable { mutableStateOf(SubscriptionPlan.YEARLY) }
    val yearly = store.yearlyPrice
    val monthly = store.monthlyPrice
    val active = store.activePlan
    when {
        active != null -> {
            Text(t(R.string.unlocked) + " · " + t(if (active == SubscriptionPlan.YEARLY) R.string.yearly else R.string.monthly),
                color = Gold)
            Action(t(R.string.manage_subscription)) { store.manageSubscriptions() }
        }
        yearly == null && monthly == null -> {
            if (store.loadingProducts) {
                Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) { CircularProgressIndicator(color = Red) }
            } else {
                Text(t(R.string.store_error))
                Action(t(R.string.retry)) { store.refresh() }
            }
        }
        else -> {
            val choice = when {
                yearly == null -> SubscriptionPlan.MONTHLY
                monthly == null -> SubscriptionPlan.YEARLY
                else -> selectedPlan
            }
            Column(Modifier.selectableGroup(), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                PlanCard(SubscriptionPlan.YEARLY, yearly, choice == SubscriptionPlan.YEARLY) {
                    selectedPlan = SubscriptionPlan.YEARLY
                }
                PlanCard(SubscriptionPlan.MONTHLY, monthly, choice == SubscriptionPlan.MONTHLY) {
                    selectedPlan = SubscriptionPlan.MONTHLY
                }
            }
            if (store.purchasing || store.loadingProducts) {
                Box(Modifier.fillMaxWidth().height(56.dp), contentAlignment = Alignment.Center) {
                    CircularProgressIndicator(color = Red)
                }
            } else {
                val trial = choice == SubscriptionPlan.YEARLY && store.yearlyHasFreeTrial
                Action(t(if (trial) R.string.start_trial else R.string.subscribe)) { store.buy(choice) }
                if (yearly == null || monthly == null) {
                    TextButton({ store.refresh() }) { Text(t(R.string.retry)) }
                }
            }
        }
    }
}

@Composable
fun MainActivity.ModelsAndPaywallView() {
    LaunchedEffect(Unit) {
        if (store.yearlyPrice == null && store.monthlyPrice == null) store.refresh()
    }
    Column(Modifier.verticalScroll(rememberScrollState()).padding(20.dp),verticalArrangement=Arrangement.spacedBy(16.dp)) {
        Title(t(R.string.speech))
        Row(Modifier.fillMaxWidth().panel(true).padding(18.dp),verticalAlignment=Alignment.CenterVertically) {
            Icon(Icons.Outlined.GraphicEq,null,tint=Red)
            Column(Modifier.weight(1f).padding(horizontal=12.dp)) {
                Title(t(R.string.instant),16)
                Text("English · "+t(R.string.offline),color=Gold,fontSize=13.sp)
            }
            Icon(Icons.Outlined.CheckCircle,null,tint=Red)
        }
        Row {
            Icon(Icons.Outlined.Lock,null,Modifier.size(16.dp),tint=Muted)
            Text("  "+t(R.string.private_video),color=Muted,fontSize=13.sp)
        }
        Box(Modifier.fillMaxWidth().panel(true)) {
            Canvas(Modifier.fillMaxWidth().height(190.dp)) {
                val w = size.width
                repeat(36) { i ->
                    val y = (i*2).dp.toPx()
                    val path = Path().apply {
                        moveTo(w*0.4f,y+110.dp.toPx())
                        cubicTo(w*0.65f,y-76.dp.toPx(),w*0.67f,y+125.dp.toPx(),w,y-12.dp.toPx())
                    }
                    drawPath(path,Red.copy(alpha=0.36f),style=Stroke(1.7f))
                }
            }
            Column(Modifier.padding(20.dp),verticalArrangement=Arrangement.spacedBy(16.dp)) {
                Row(verticalAlignment=Alignment.CenterVertically) {
                    Image(painterResource(R.mipmap.ic_launcher),null,Modifier.size(28.dp))
                    Spacer(Modifier.width(10.dp))
                    Title(t(R.string.pro),26)
                }
                listOf(R.string.unlimited,R.string.watermark,R.string.pro_export).forEach {
                    Row { Icon(Icons.Outlined.Check,null,Modifier.size(19.dp),tint=Red); Text("  "+t(it)) }
                }
                HorizontalDivider(color=Edge)
                Text(t(R.string.free_limit),fontSize=13.sp,color=Muted)
                SubscriptionOptions()
            }
        }
        Text(t(R.string.auto_renew_terms), color = Muted, fontSize = 13.sp, lineHeight = 19.sp)
        Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally) {
            TextButton({ store.refresh(true) }, enabled = !store.purchasing) { Text(t(R.string.restore)) }
            if (!store.pro) {
                TextButton({ store.manageSubscriptions() }) { Text(t(R.string.manage_subscription)) }
            }
            Row(Modifier.fillMaxWidth()) {
                TextButton({ openLink(privacyUrl) }, Modifier.weight(1f)) { Text(t(R.string.privacy)) }
                TextButton({ openLink(termsUrl) }, Modifier.weight(1f)) { Text(t(R.string.terms)) }
            }
        }
    }
}
@Composable
private fun Setting(label: String, value: String = "", click: () -> Unit) {
    Row(Modifier.fillMaxWidth().clickable(onClick=click).padding(15.dp),verticalAlignment=Alignment.CenterVertically) {
        Text(label,Modifier.weight(1f))
        Text(value,color=Gold,fontSize=13.sp)
    }
    HorizontalDivider(color=Edge)
}
@Composable
private fun SelectSetting(label: String, value: String, options: List<String>, select: (Int) -> Unit) {
    var expanded by remember { mutableStateOf(false) }
    Box {
        Setting(label,value) { expanded=true }
        DropdownMenu(expanded,{ expanded=false }) {
            options.forEachIndexed { i,s -> DropdownMenuItem({ Text(s) },{ expanded=false; select(i) }) }
        }
    }
}
@Composable
fun MainActivity.SettingsView() {
    var about by remember { mutableStateOf(false) }
    Column(Modifier.verticalScroll(rememberScrollState()).padding(20.dp)) {
        Row(Modifier.fillMaxWidth().panel(true).clickable { go(Screen.MODELS) }.padding(18.dp),
            verticalAlignment=Alignment.CenterVertically) {
            Image(painterResource(R.mipmap.ic_launcher),null,Modifier.size(58.dp))
            Column(Modifier.padding(start=12.dp)) {
                Title(t(if (store.pro) R.string.unlocked else R.string.pro))
                Text(t(R.string.models),color=Muted)
            }
        }
        Spacer(Modifier.height(16.dp))
        Column(Modifier.panel()) {
            SelectSetting(t(R.string.language),languageNames[languages.indexOf(language)],languageNames) {
                language=languages[it]; settings()
            }
            Setting(t(R.string.privacy)) { openLink(privacyUrl) }
            Setting(t(R.string.terms)) { openLink(termsUrl) }
            val rates = listOf(0,24,25,30,60)
            val labels = rates.map { if (it == 0) t(R.string.original) else "$it FPS" }
            SelectSetting(t(R.string.default_fps),labels[rates.indexOf(fps)],labels) { fps=rates[it]; settings() }
            val names = presetNames.map { t(it) }
            SelectSetting(t(R.string.caption_style),names[style],names) { style=it; settings() }
            Setting(t(R.string.rate)) { openLink("https://play.google.com/store/apps/details?id=$packageName") }
            Setting(t(R.string.restore)) { store.refresh(true) }
            Setting(t(R.string.manage_subscription)) { store.manageSubscriptions() }
            Setting(t(R.string.about),"1.0") { about=true }
        }
    }
    if (about) AlertDialog(onDismissRequest={about=false},title={Title("CueWeave 1.0")},
        text={Text("Inter · SIL OFL 1.1\nVosk · Apache 2.0\nMedia3 · Apache 2.0")},
        confirmButton={ TextButton({about=false}) { Text("OK") } })
}
