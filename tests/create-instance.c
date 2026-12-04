#include <stdio.h>
#include <vulkan/vulkan.h>

int main(void) {
    const VkApplicationInfo application = {
        .sType = VK_STRUCTURE_TYPE_APPLICATION_INFO,
        .apiVersion = VK_API_VERSION_1_0,
    };
    const VkInstanceCreateInfo request = {
        .sType = VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO,
        .pApplicationInfo = &application,
    };
    VkInstance instance;
    const VkResult result = vkCreateInstance(&request, NULL, &instance);
    if (result != VK_SUCCESS) {
        fprintf(stderr, "vkCreateInstance returned %d\n", result);
        return 1;
    }
    vkDestroyInstance(instance, NULL);
    return 0;
}
