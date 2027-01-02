// Made by tools/login-words.py from the desktop's word book. Do not edit by hand.
.pragma library
var words = {
 "de": {
  "Wrong user name or password": "Falscher Benutzername oder falsches Passwort",
  "User name": "Benutzername",
  "Password": "Passwort",
  "Hide": "Ausblenden",
  "Show": "Zeigen",
  "Sleep": "Bereitschaft",
  "Restart": "Neu starten",
  "Shut down": "Herunterfahren"
 },
 "es": {
  "Wrong user name or password": "Usuario o contraseña incorrectos",
  "User name": "Nombre de usuario",
  "Password": "Contraseña",
  "Hide": "Ocultar",
  "Show": "Mostrar",
  "Sleep": "Suspender",
  "Restart": "Reiniciar",
  "Shut down": "Apagar"
 },
 "fr": {
  "Wrong user name or password": "Nom d'utilisateur ou mot de passe incorrect",
  "User name": "Nom d'utilisateur",
  "Password": "Mot de passe",
  "Hide": "Masquer",
  "Show": "Afficher",
  "Sleep": "Veille",
  "Restart": "Redémarrer",
  "Shut down": "Éteindre"
 },
 "hi": {
  "Wrong user name or password": "गलत यूज़र नाम या पासवर्ड",
  "User name": "यूज़र नाम",
  "Password": "पासवर्ड",
  "Hide": "छिपाएँ",
  "Show": "दिखाएँ",
  "Sleep": "स्लीप",
  "Restart": "रीस्टार्ट",
  "Shut down": "बंद करें"
 },
 "it": {
  "Wrong user name or password": "Nome utente o password errati",
  "User name": "Nome utente",
  "Password": "Password",
  "Hide": "Nascondi",
  "Show": "Mostra",
  "Sleep": "Sospendi",
  "Restart": "Riavvia",
  "Shut down": "Spegni"
 },
 "pt_BR": {
  "Wrong user name or password": "Nome de usuário ou senha incorretos",
  "User name": "Nome de usuário",
  "Password": "Senha",
  "Hide": "Ocultar",
  "Show": "Mostrar",
  "Sleep": "Suspender",
  "Restart": "Reiniciar",
  "Shut down": "Desligar"
 },
 "ru": {
  "Wrong user name or password": "Неверное имя пользователя или пароль",
  "User name": "Имя пользователя",
  "Password": "Пароль",
  "Hide": "Скрыть",
  "Show": "Показать",
  "Sleep": "Сон",
  "Restart": "Перезагрузить",
  "Shut down": "Выключить"
 },
 "zh_CN": {
  "Wrong user name or password": "用户名或密码错误",
  "User name": "用户名",
  "Password": "密码",
  "Hide": "隐藏",
  "Show": "显示",
  "Sleep": "睡眠",
  "Restart": "重启",
  "Shut down": "关机"
 }
};
function t(text, language) {
    var book = words[language] || words[Object.keys(words).find(k => k.split("_")[0] === language.split("_")[0])] || {};
    return book[text] || text;
}
